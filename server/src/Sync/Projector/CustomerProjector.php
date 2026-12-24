<?php

namespace App\Sync\Projector;

use App\Http\ApiException;
use App\Http\Json;
use App\Support\Ids;
use App\Sync\EventContext;
use App\Sync\RejectEvent;

/**
 * Fiches clients et crédit (US13, US14) :
 * - customer.upserted : nom et numéro (le « Client divers » est créé par le serveur avec le commerce) ;
 * - customer.credit_limit_set : plafond de crédit, gérant ou propriétaire (RoleMatrix), tracé ;
 * - credit.repaid : remboursement ; en espèces, il entre dans la caisse de la session.
 */
final class CustomerProjector extends BaseProjector
{
    protected const TYPES = ['customer.upserted', 'customer.credit_limit_set', 'credit.repaid'];

    private const MAX_LIMIT = 100_000_000;

    public function project(EventContext $e): int
    {
        return match ($e->type) {
            'customer.upserted' => $this->upsert($e),
            'customer.credit_limit_set' => $this->limit($e),
            default => $this->repaid($e),
        };
    }

    private function upsert(EventContext $e): int
    {
        $id = $this->uuid($e, 'customer_id');
        $this->guardForeign('customers', $id, $e->shopId);
        $msisdn = $e->get('msisdn');
        if (null !== $msisdn) {
            try {
                $msisdn = Json::msisdn(['msisdn' => $msisdn]);
            } catch (ApiException) {
                throw new RejectEvent('Numéro de téléphone invalide.');
            }
        }
        $row = ['name' => $this->text($e, 'name', 120), 'msisdn' => $msisdn, 'updated_at' => $e->occurredAt];
        if (false === $this->ownRow('customers', $id, $e->shopId)) {
            $this->db->insert('customers', ['id' => $id, 'shop_id' => $e->shopId, 'credit_limit' => 0, 'balance' => 0, 'points' => 0, 'is_default' => false] + $row, ['is_default' => 'boolean']);
        } else {
            $this->db->update('customers', $row, ['id' => $id]);
        }
        $this->changes->snapshot($e->shopId, 'customer', 'customers', $id);

        return 0;
    }

    /** @return array<string, mixed> */
    private function named(EventContext $e): array
    {
        $id = $this->uuid($e, 'customer_id');
        $customer = $this->ownRow('customers', $id, $e->shopId);
        if (false === $customer) {
            throw new RejectEvent('Client inconnu.');
        }
        if ($customer['is_default']) {
            throw new RejectEvent('Le client divers n’a pas de crédit.');
        }

        return $customer;
    }

    private function limit(EventContext $e): int
    {
        $customer = $this->named($e);
        $limit = $this->amount($e->get('limit'), 'limit');
        if ($limit > self::MAX_LIMIT) {
            throw new RejectEvent('Plafond trop élevé.');
        }
        $this->db->insert('customer_limit_changes', [
            'id' => Ids::new(), 'shop_id' => $e->shopId, 'customer_id' => $customer['id'],
            'old_limit' => (int) $customer['credit_limit'], 'new_limit' => $limit, 'user_id' => $e->userId, 'occurred_at' => $e->occurredAt,
        ]);
        $this->db->update('customers', ['credit_limit' => $limit, 'updated_at' => $e->occurredAt], ['id' => $customer['id']]);
        $this->changes->snapshot($e->shopId, 'customer', 'customers', $customer['id']);

        return 0;
    }

    /**
     * Le téléphone refuse un remboursement au-delà de l'encours qu'il connaît. Deux téléphones hors ligne
     * peuvent pourtant encaisser le même encours : l'argent est reçu, on l'enregistre et on alerte.
     */
    private function repaid(EventContext $e): int
    {
        $id = $this->uuid($e, 'repayment_id');
        $this->guardForeign('credit_repayments', $id, $e->shopId);
        if (false !== $this->ownRow('credit_repayments', $id, $e->shopId)) {
            throw new RejectEvent('Remboursement déjà enregistré.');
        }
        $customer = $this->named($e);
        $sessionId = $this->uuid($e, 'session_id', false) ?? $e->sessionId;
        $session = null === $sessionId ? false : $this->ownRow('cash_sessions', $sessionId, $e->shopId);
        if (false === $session) {
            throw new RejectEvent('Session de caisse inconnue.');
        }
        $method = $e->get('method');
        if (!in_array($method, ['cash', 'mobile_money'], true)) {
            throw new RejectEvent('Moyen de remboursement inconnu (cash ou mobile_money).');
        }
        $amount = $this->amount($e->get('amount'), 'amount');
        if (0 === $amount) {
            throw new RejectEvent('Montant nul.');
        }
        $this->db->insert('credit_repayments', [
            'id' => $id, 'shop_id' => $e->shopId, 'customer_id' => $customer['id'], 'session_id' => $sessionId,
            'method' => $method, 'amount' => $amount, 'user_id' => $e->userId, 'occurred_at' => $e->occurredAt,
        ]);
        if ('cash' === $method) {
            $this->db->insert('cash_movements', [
                'id' => $id, 'shop_id' => $e->shopId, 'session_id' => $sessionId, 'type' => 'in',
                'reason' => 'remboursement_credit', 'label' => mb_substr('Remboursement crédit · '.$customer['name'], 0, 255),
                'amount' => $amount, 'user_id' => $e->userId, 'occurred_at' => $e->occurredAt,
            ]);
        }
        $balance = (int) $customer['balance'] - $amount;
        $this->db->update('customers', ['balance' => $balance, 'updated_at' => $e->occurredAt], ['id' => $customer['id']]);
        $this->changes->snapshot($e->shopId, 'customer', 'customers', $customer['id']);
        if ($balance < 0) {
            $this->alerts->raise($e->shopId, 'credit_overpaid', sprintf(
                'Remboursement de « %s » au-delà de son encours : %s F trop perçus (deux téléphones ?). À rendre ou à garder en avoir.',
                $customer['name'], number_format(-$balance, 0, ',', ' ')
            ), $customer['id'], 'manager', false);

            return 1;
        }

        return 0;
    }
}
