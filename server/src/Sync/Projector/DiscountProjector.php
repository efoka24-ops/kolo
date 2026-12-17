<?php

namespace App\Sync\Projector;

use App\Sync\EventContext;
use App\Sync\RejectEvent;

/** discount.upserted (FR-026) : liste de remises en montant, tenue par le gérant, retirée par « active: false ». */
final class DiscountProjector extends BaseProjector
{
    protected const TYPES = ['discount.upserted'];

    public function project(EventContext $e): int
    {
        $id = $this->uuid($e, 'discount_id');
        $this->guardForeign('discounts', $id, $e->shopId);
        $amount = $this->amount($e->get('amount'), 'amount');
        if (0 === $amount) {
            throw new RejectEvent('Une remise doit avoir un montant.');
        }
        $row = [
            'label' => $this->text($e, 'label', 60), 'amount' => $amount,
            'active' => false !== $e->get('active', true), 'updated_at' => $e->occurredAt,
        ];
        if (false === $this->ownRow('discounts', $id, $e->shopId)) {
            $this->db->insert('discounts', ['id' => $id, 'shop_id' => $e->shopId] + $row, ['active' => 'boolean']);
        } else {
            $this->db->update('discounts', $row, ['id' => $id], ['active' => 'boolean']);
        }
        $this->changes->snapshot($e->shopId, 'discount', 'discounts', $id);

        return 0;
    }
}
