<?php

namespace App\Sync\Projector;

use App\Sync\EventContext;
use App\Sync\Loyalty;
use App\Sync\RejectEvent;

/**
 * loyalty.redeemed : points convertis en remise au panier (la remise est dans le discount_total de la vente) ;
 * loyalty_settings.updated : barème du commerce (gérant ou propriétaire).
 */
final class LoyaltyProjector extends BaseProjector
{
    protected const TYPES = ['loyalty.redeemed', 'loyalty_settings.updated'];

    public function project(EventContext $e): int
    {
        return 'loyalty.redeemed' === $e->type ? $this->redeem($e) : $this->settings($e);
    }

    private function redeem(EventContext $e): int
    {
        $customer = $this->ownRow('customers', $this->uuid($e, 'customer_id'), $e->shopId);
        if (false === $customer) {
            throw new RejectEvent('Client inconnu.');
        }
        if ($customer['is_default']) {
            throw new RejectEvent('Le client divers n’a pas de points.');
        }
        $points = $e->get('points');
        if (!is_int($points) || $points <= 0) {
            throw new RejectEvent('Nombre de points invalide.');
        }
        // Le téléphone vérifie le solde qu'il connaît ; deux téléphones hors ligne peuvent dépenser les mêmes points.
        $balance = Loyalty::move($this->db, $e->shopId, $customer['id'], $this->uuid($e, 'sale_id', false), 'redeem', -$points, $e->occurredAt);
        $this->changes->snapshot($e->shopId, 'customer', 'customers', $customer['id']);
        if ($balance < 0) {
            $this->alerts->raise($e->shopId, 'loyalty_negative', sprintf(
                'Points de « %s » dépensés au-delà du solde (%d points). Deux téléphones ont sans doute converti les mêmes points.',
                $customer['name'], $balance
            ), $customer['id'], 'manager', false);

            return 1;
        }

        return 0;
    }

    private function settings(EventContext $e): int
    {
        $row = [];
        foreach (array_keys(Loyalty::DEFAULTS) as $k) {
            $v = $e->get($k);
            if (!is_int($v) || $v <= 0 || $v > 1_000_000) {
                throw new RejectEvent(sprintf('Valeur « %s » invalide.', $k));
            }
            $row[$k] = $v;
        }
        $row['updated_at'] = $e->occurredAt;
        if (false === $this->db->fetchOne('SELECT 1 FROM loyalty_settings WHERE id = ?', [$e->shopId])) {
            $this->db->insert('loyalty_settings', ['id' => $e->shopId] + $row);
        } else {
            $this->db->update('loyalty_settings', $row, ['id' => $e->shopId]);
        }
        $this->changes->snapshot($e->shopId, 'loyalty_settings', 'loyalty_settings', $e->shopId);

        return 0;
    }
}
