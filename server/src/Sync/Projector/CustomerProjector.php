<?php

namespace App\Sync\Projector;

use App\Http\ApiException;
use App\Http\Json;
use App\Sync\EventContext;
use App\Sync\RejectEvent;

/** customer.upserted : fiche client (le « Client divers » est créé par le serveur avec le commerce). */
final class CustomerProjector extends BaseProjector
{
    protected const TYPES = ['customer.upserted'];

    public function project(EventContext $e): int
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
}
