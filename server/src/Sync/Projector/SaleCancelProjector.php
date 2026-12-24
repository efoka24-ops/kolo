<?php

namespace App\Sync\Projector;

use App\Integrations\MobileMoney\MobileMoneyPayments;
use App\Support\Ids;
use App\Support\Qty;
use App\Support\Rules;
use App\Sync\Alerts;
use App\Sync\ChangeLog;
use App\Sync\EventContext;
use App\Sync\Loyalty;
use App\Sync\RejectEvent;
use Doctrine\DBAL\Connection;

/**
 * sale.cancelled (FR-027, FR-028) : écriture inverse. Le ticket d'origine garde son numéro et ses montants ;
 * une vente inverse, aux montants négatifs, est portée par la session ouverte de celui qui annule.
 * Une session déjà clôturée n'est donc jamais modifiée.
 */
final class SaleCancelProjector extends BaseProjector
{
    protected const TYPES = ['sale.cancelled'];

    /** Le Cameroun est à UTC+1 toute l'année. */
    private const TIMEZONE = 'Africa/Douala';

    public function __construct(Connection $db, ChangeLog $changes, Alerts $alerts, private readonly MobileMoneyPayments $mobileMoney)
    {
        parent::__construct($db, $changes, $alerts);
    }

    public function project(EventContext $e): int
    {
        $sale = $this->ownRow('sales', $this->uuid($e, 'sale_id'), $e->shopId);
        if (false === $sale) {
            throw new RejectEvent('Vente inconnue.');
        }
        if ('validated' !== $sale['status']) {
            throw new RejectEvent('Vente déjà annulée.');
        }
        $reverseId = $this->uuid($e, 'reverse_sale_id');
        if (false !== $this->db->fetchOne('SELECT 1 FROM sales WHERE id = ?', [$reverseId])) {
            throw new RejectEvent('Identifiant déjà utilisé.');
        }
        $reason = $this->text($e, 'reason', 255);
        $authorizedBy = $this->authorizer($e);

        $sessionId = $this->uuid($e, 'session_id', false) ?? $e->sessionId;
        $session = null === $sessionId ? false : $this->ownRow('cash_sessions', $sessionId, $e->shopId);
        if (false === $session || 'open' !== $session['status'] || $session['user_id'] !== $e->userId) {
            throw new RejectEvent('Il faut une caisse ouverte pour annuler une vente.');
        }

        $this->db->insert('sales', [
            'id' => $reverseId, 'shop_id' => $e->shopId, 'session_id' => $sessionId, 'device_id' => $e->deviceId,
            'user_id' => $e->userId, 'customer_id' => $sale['customer_id'], 'ticket_no' => 'A-'.$sale['ticket_no'],
            'subtotal' => -(int) $sale['subtotal'], 'discount_total' => -(int) $sale['discount_total'], 'total' => -(int) $sale['total'],
            'change_given' => 0, 'status' => 'reversal', 'cancels_sale_id' => $sale['id'],
            'cancel_reason' => $reason, 'cancelled_by' => $authorizedBy, 'occurred_at' => $e->occurredAt,
        ]);
        $this->db->update('sales', ['status' => 'cancelled', 'cancel_reason' => $reason, 'cancelled_by' => $authorizedBy], ['id' => $sale['id']]);

        foreach ($this->db->fetchAllAssociative('SELECT * FROM sale_lines WHERE sale_id = ?', [$sale['id']]) as $l) {
            $qty = Qty::toMilli((string) $l['qty']);
            $this->db->insert('sale_lines', [
                'id' => Ids::new(), 'sale_id' => $reverseId, 'product_id' => $l['product_id'], 'name_snapshot' => $l['name_snapshot'],
                'unit_price' => $l['unit_price'], 'qty' => Qty::fromMilli(-$qty), 'line_total' => -(int) $l['line_total'],
                'purchase_price' => $l['purchase_price'],
            ]);
            $this->moveStock($e, $l['product_id'], 'sale_cancel', $qty, $reason, 'sale', $reverseId);
            $this->changes->snapshot($e->shopId, 'product', 'products', $l['product_id']);
        }

        $credit = 0;
        foreach ($this->db->fetchAllAssociative('SELECT * FROM payments WHERE sale_id = ?', [$sale['id']]) as $p) {
            // Le remboursement mobile money reste à faire tant que l'opérateur ne l'a pas confirmé.
            $refund = 'mobile_money' === $p['method'] && 'confirmed' === $p['status']
                ? $this->mobileMoney->refundCancelled($e->shopId, $p['id'], (int) $p['amount'], $p['operator_ref'], $sale['ticket_no'])
                : null;
            $this->db->insert('payments', [
                'id' => Ids::new(), 'sale_id' => $reverseId, 'method' => $p['method'], 'amount' => -(int) $p['amount'],
                'operator_ref' => $p['operator_ref'],
                'status' => 'mobile_money' === $p['method'] && 'refunded' !== $refund ? 'pending' : 'confirmed',
            ]);
            if ('credit' === $p['method']) {
                $credit += (int) $p['amount'];
            }
        }
        if ($credit > 0) {
            $balance = (int) $this->db->fetchOne('SELECT balance FROM customers WHERE id = ?', [$sale['customer_id']]);
            $this->db->update('customers', ['balance' => $balance - $credit, 'updated_at' => $e->occurredAt], ['id' => $sale['customer_id']]);
            $this->changes->snapshot($e->shopId, 'customer', 'customers', $sale['customer_id']);
        }
        // Points de la vente annulée : les gagnés sont repris, les convertis en remise sont rendus
        // (le solde peut devenir négatif, rien n'est perdu).
        $net = null === $sale['customer_id'] ? 0 : (int) $this->db->fetchOne(
            "SELECT COALESCE(SUM(points), 0) FROM loyalty_movements WHERE sale_id = ? AND type IN ('earn', 'redeem')",
            [$sale['id']]
        );
        if (0 !== $net) {
            Loyalty::move($this->db, $e->shopId, $sale['customer_id'], $sale['id'], 'reverse', -$net, $e->occurredAt);
            $this->changes->snapshot($e->shopId, 'customer', 'customers', $sale['customer_id']);
        }

        return $this->checkRatio($e, $sale['user_id']);
    }

    /** Gérant ou propriétaire ; un caissier seulement pour lui-même et s'il en a reçu le droit. */
    private function authorizer(EventContext $e): string
    {
        $id = $this->uuid($e, 'authorized_by');
        $m = $this->db->fetchAssociative(
            "SELECT role, can_cancel_sales FROM memberships WHERE user_id = ? AND shop_id = ? AND status = 'active'",
            [$id, $e->shopId]
        );
        $allowed = false !== $m && (in_array($m['role'], ['owner', 'manager'], true) || ($id === $e->userId && (bool) $m['can_cancel_sales']));
        if (!$allowed) {
            throw new RejectEvent('Annulation non autorisée.');
        }

        return $id;
    }

    /** Plus de N % (10 par défaut, réglable) des ventes du jour annulées pour un caissier : une seule alerte par personne et par jour. */
    private function checkRatio(EventContext $e, string $cashierId): int
    {
        $tz = new \DateTimeZone(self::TIMEZONE);
        try {
            $start = (new \DateTimeImmutable($e->occurredAt))->setTimezone($tz)->setTime(0, 0);
        } catch (\Exception) {
            throw new RejectEvent('Date invalide.');
        }
        $utc = new \DateTimeZone('UTC');
        $from = $start->setTimezone($utc)->format('Y-m-d\TH:i:s');
        $to = $start->modify('+1 day')->setTimezone($utc)->format('Y-m-d\TH:i:s');
        $row = $this->db->fetchAssociative(
            "SELECT COUNT(*) AS n, COALESCE(SUM(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END), 0) AS c
               FROM sales WHERE shop_id = ? AND user_id = ? AND cancels_sale_id IS NULL AND occurred_at >= ? AND occurred_at < ?",
            [$e->shopId, $cashierId, $from, $to]
        );
        $n = (int) $row['n'];
        $c = (int) $row['c'];
        $limit = Rules::value($this->db, 'cancel_ratio_percent');
        if ($c * 100 <= $n * $limit) {
            return 0;
        }
        $ref = $cashierId.':'.$start->format('Y-m-d');
        if (false !== $this->db->fetchOne("SELECT 1 FROM alerts WHERE shop_id = ? AND type = 'cancel_ratio' AND subject_ref = ?", [$e->shopId, $ref])) {
            return 0;
        }
        $name = $this->db->fetchOne('SELECT name FROM users WHERE id = ?', [$cashierId]);
        $this->alerts->raise($e->shopId, 'cancel_ratio', sprintf(
            'Ventes annulées aujourd\'hui pour %s : %d sur %d, soit plus de %d %%. Il y a souvent une raison simple : à voir ensemble.',
            $name ?: 'un membre de l\'équipe', $c, $n, $limit
        ), $ref);

        return 1;
    }
}
