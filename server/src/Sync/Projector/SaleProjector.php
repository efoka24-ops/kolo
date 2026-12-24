<?php

namespace App\Sync\Projector;

use App\Support\Ids;
use App\Support\Qty;
use App\Sync\EventContext;
use App\Sync\Loyalty;
use App\Sync\RejectEvent;

/**
 * sale.validated (FR-020 à FR-028) : la vente est enregistrée telle que faite au comptoir.
 * Le serveur constate ce qu'un téléphone seul ne pouvait pas voir (survente, trou de numérotation,
 * encours au-delà du plafond) et lève une alerte, sans jamais refuser la vente.
 */
final class SaleProjector extends BaseProjector
{
    protected const TYPES = ['sale.validated'];

    private const METHODS = ['cash', 'mobile_money', 'credit'];

    public function project(EventContext $e): int
    {
        $id = $this->uuid($e, 'sale_id');
        $this->guardForeign('sales', $id, $e->shopId);
        if (false !== $this->ownRow('sales', $id, $e->shopId)) {
            throw new RejectEvent('Vente déjà enregistrée.');
        }
        $sessionId = $this->uuid($e, 'session_id', false) ?? $e->sessionId;
        $session = null === $sessionId ? false : $this->ownRow('cash_sessions', $sessionId, $e->shopId);
        if (false === $session) {
            throw new RejectEvent('Session de caisse inconnue.');
        }
        $customerId = $this->uuid($e, 'customer_id', false);
        $customer = null === $customerId ? null : $this->ownRow('customers', $customerId, $e->shopId);
        if (false === $customer) {
            throw new RejectEvent('Client inconnu.');
        }

        $ticket = $e->get('ticket_no');
        if (!is_string($ticket) || !preg_match('/^([A-Z0-9]{2,8})-(\d{6})$/', $ticket, $tm)) {
            throw new RejectEvent('Numéro de ticket invalide.');
        }
        if (false !== $this->db->fetchOne('SELECT 1 FROM sales WHERE shop_id = ? AND ticket_no = ?', [$e->shopId, $ticket])) {
            throw new RejectEvent(sprintf('Ticket %s déjà utilisé.', $ticket));
        }

        // Lignes et totaux : tout doit tomber juste, au franc près.
        $lines = $e->get('lines');
        if (!is_array($lines) || [] === $lines || !array_is_list($lines) || count($lines) > 500) {
            throw new RejectEvent('Lignes de vente absentes ou trop nombreuses.');
        }
        $subtotal = 0;
        $rows = [];
        foreach ($lines as $i => $l) {
            if (!is_array($l) || !Ids::isUuid($l['product_id'] ?? null)) {
                throw new RejectEvent(sprintf('Ligne %d invalide.', $i + 1));
            }
            $product = $this->ownRow('products', strtolower($l['product_id']), $e->shopId);
            if (false === $product) {
                throw new RejectEvent(sprintf('Produit inconnu à la ligne %d.', $i + 1));
            }
            $qty = $this->qty($l['qty'] ?? null, 'qty');
            $price = $this->amount($l['unit_price'] ?? null, 'unit_price');
            $lineTotal = $this->amount($l['line_total'] ?? null, 'line_total');
            if ($qty <= 0 || $lineTotal !== intdiv($price * $qty + 500, 1000)) {
                throw new RejectEvent(sprintf('Total faux à la ligne %d.', $i + 1));
            }
            $subtotal += $lineTotal;
            $rows[] = [$product, $qty, $price, $lineTotal, is_string($l['name'] ?? null) ? mb_substr($l['name'], 0, 120) : $product['name']];
        }
        $discount = $this->amount($e->get('discount_total', 0), 'discount_total');
        $total = $this->amount($e->get('total'), 'total');
        if ($subtotal !== $this->amount($e->get('subtotal'), 'subtotal') || $total !== $subtotal - $discount) {
            throw new RejectEvent('Totaux de la vente incohérents.');
        }

        $payments = $e->get('payments');
        if (!is_array($payments) || [] === $payments || !array_is_list($payments)) {
            throw new RejectEvent('Paiement absent.');
        }
        $paid = 0;
        $credit = 0;
        foreach ($payments as $p) {
            if (!is_array($p) || !in_array($p['method'] ?? null, self::METHODS, true)) {
                throw new RejectEvent('Moyen de paiement inconnu.');
            }
            $amt = $this->amount($p['amount'] ?? null, 'amount');
            $paid += $amt;
            if ('credit' === $p['method']) {
                $credit += $amt;
            }
        }
        if ($paid !== $total) {
            throw new RejectEvent('La somme des paiements ne correspond pas au total.');
        }
        if ($credit > 0 && (null === $customer || $customer['is_default'])) {
            throw new RejectEvent('Une vente à crédit doit être faite à un client nommé.');
        }

        $this->db->insert('sales', [
            'id' => $id, 'shop_id' => $e->shopId, 'session_id' => $sessionId, 'device_id' => $e->deviceId,
            'user_id' => $e->userId, 'customer_id' => $customerId, 'ticket_no' => $ticket,
            'subtotal' => $subtotal, 'discount_total' => $discount, 'total' => $total,
            'change_given' => $this->amount($e->get('change_given', 0), 'change_given'),
            'status' => 'validated', 'occurred_at' => $e->occurredAt,
        ]);
        $alerts = 0;
        foreach ($rows as [$product, $qty, $price, $lineTotal, $name]) {
            $this->db->insert('sale_lines', [
                'id' => Ids::new(), 'sale_id' => $id, 'product_id' => $product['id'], 'name_snapshot' => $name,
                'unit_price' => $price, 'qty' => Qty::fromMilli($qty), 'line_total' => $lineTotal,
                'purchase_price' => $product['last_purchase_price'],
            ]);
            $left = $this->moveStock($e, $product['id'], 'sale', -$qty, null, 'sale', $id);
            // Survente (T095) : une seule alerte ouverte par produit ; la carte du téléphone lit le stock à jour.
            if ($left < 0 && false === $this->alerts->openFor($e->shopId, 'oversell', $product['id'])) {
                $oversold = min($qty, -$left);
                $cashier = $this->db->fetchOne('SELECT name FROM users WHERE id = ?', [$e->userId]);
                $this->alerts->raise($e->shopId, 'oversell', sprintf(
                    'Produit %s en rupture de stock observée, %s unité%s vendue%s hors stock (%s). À régulariser.',
                    $product['name'], Qty::display($oversold), $oversold > 1000 ? 's' : '', $oversold > 1000 ? 's' : '', $cashier ?: 'caisse '.$ticket
                ), $product['id'], 'manager');
                ++$alerts;
            }
            $this->changes->snapshot($e->shopId, 'product', 'products', $product['id']);
        }
        foreach ($payments as $p) {
            $status = 'confirmed';
            if ('mobile_money' === $p['method']) {
                // Le statut connu du serveur (réponse de l'opérateur) prime sur celui du téléphone.
                $known = Ids::isUuid($p['payment_id'] ?? null)
                    ? $this->db->fetchAssociative('SELECT status, operator_ref FROM mobile_money_payments WHERE id = ? AND shop_id = ?', [strtolower($p['payment_id']), $e->shopId])
                    : false;
                $status = false !== $known ? ('confirmed' === $known['status'] ? 'confirmed' : 'pending') : 'pending';
                if (false !== $known && null !== $known['operator_ref']) {
                    $p['operator_ref'] = $known['operator_ref'];
                }
            }
            $this->db->insert('payments', [
                'id' => Ids::isUuid($p['payment_id'] ?? null) ? strtolower($p['payment_id']) : Ids::new(),
                'sale_id' => $id, 'method' => $p['method'], 'amount' => $p['amount'],
                'operator_ref' => is_string($p['operator_ref'] ?? null) ? mb_substr($p['operator_ref'], 0, 64) : null,
                'status' => $status,
            ]);
        }

        if ($credit > 0) {
            $balance = (int) $customer['balance'] + $credit;
            $this->db->update('customers', ['balance' => $balance, 'updated_at' => $e->occurredAt], ['id' => $customerId]);
            if ($balance > (int) $customer['credit_limit']) {
                $this->alerts->raise($e->shopId, 'credit_over_limit', sprintf(
                    'Encours de « %s » : %s F, au-delà du plafond de %s F.',
                    $customer['name'], number_format($balance, 0, ',', ' '), number_format((int) $customer['credit_limit'], 0, ',', ' ')
                ), $customerId, 'manager', false);
                ++$alerts;
            }
            $this->changes->snapshot($e->shopId, 'customer', 'customers', $customerId);
        }

        // Fidélité (FR-042) : points sur le total payé, jamais pour le client divers.
        if (null !== $customer && !$customer['is_default']) {
            $points = Loyalty::pointsFor($total, Loyalty::settings($this->db, $e->shopId)['fcfa_per_point']);
            if ($points > 0) {
                Loyalty::move($this->db, $e->shopId, $customerId, $id, 'earn', $points, $e->occurredAt);
                $this->changes->snapshot($e->shopId, 'customer', 'customers', $customerId);
            }
        }

        $alerts += $this->checkSeries($e, $tm[1], (int) $tm[2], $ticket);
        $alerts += $this->checkDue($e);

        return $alerts;
    }

    /**
     * Spec 002, FR-009 : une vente datée d'après l'échéance (délai de grâce compris) d'un commerce
     * impayé est acceptée — rien n'est perdu — mais signalée, une fois par jour, dans les alertes.
     */
    private function checkDue(EventContext $e): int
    {
        $limit = $this->db->fetchOne('SELECT COALESCE(blocked_after, access_until) FROM shops WHERE id = ?', [$e->shopId]);
        if (!is_string($limit) || '' === $limit) {
            return 0;
        }
        $day = (new \DateTimeImmutable($e->occurredAt))->setTimezone(new \DateTimeZone('Africa/Douala'))->format('Y-m-d');
        if ($day <= $limit) {
            return 0;
        }
        $ref = 'due:'.$day;
        if (false !== $this->db->fetchOne("SELECT 1 FROM alerts WHERE shop_id = ? AND type = 'sale_after_due' AND subject_ref = ?", [$e->shopId, $ref])) {
            return 0;
        }
        $this->alerts->raise($e->shopId, 'sale_after_due', sprintf(
            'Ventes du %s enregistrées après l’échéance (accès jusqu’au %s, abonnement non payé). Elles sont gardées.',
            implode('/', array_reverse(explode('-', $day))), implode('/', array_reverse(explode('-', $limit)))
        ), $ref, 'owner', false);

        return 1;
    }

    /** Hypothèse A3 : une série de tickets par téléphone, sans trou. */
    private function checkSeries(EventContext $e, string $prefix, int $number, string $ticket): int
    {
        $series = $this->db->fetchOne('SELECT series_prefix FROM devices WHERE id = ?', [$e->deviceId]);
        if ($series !== $prefix) {
            $this->alerts->raise($e->shopId, 'ticket_series', sprintf('Ticket %s émis hors de la série %s de ce téléphone.', $ticket, $series ?: '—'), $e->deviceId, 'manager', false);

            return 1;
        }
        $last = $this->db->fetchOne(
            'SELECT MAX(ticket_no) FROM sales WHERE device_id = ? AND ticket_no LIKE ? AND id <> ?',
            [$e->deviceId, $prefix.'-%', $e->get('sale_id')]
        );
        $expected = null === $last || false === $last ? 1 : (int) substr($last, -6) + 1;
        if ($number !== $expected) {
            $this->alerts->raise($e->shopId, 'ticket_gap', sprintf(
                'Numérotation des tickets : %s reçu, %s-%06d attendu. Un ticket manque peut-être.',
                $ticket, $prefix, $expected
            ), $e->deviceId, 'manager', false);

            return 1;
        }

        return 0;
    }
}
