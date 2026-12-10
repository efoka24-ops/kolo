<?php

namespace App\Sync\Projector;

use App\Support\Clock;
use App\Sync\EventContext;
use App\Sync\RejectEvent;

/** shop.updated : fiche du commerce (propriétaire seulement, contrôlé par RoleMatrix). */
final class ShopProjector extends BaseProjector
{
    protected const TYPES = ['shop.updated'];

    private const FIELDS = ['name' => 120, 'address' => 255, 'rccm' => 64, 'niu' => 64, 'sector' => 64];

    public function project(EventContext $e): int
    {
        $set = [];
        foreach (self::FIELDS as $k => $max) {
            if (array_key_exists($k, $e->payload)) {
                $set[$k] = $this->text($e, $k, $max, 'name' === $k);
            }
        }
        if (array_key_exists('tax_regime', $e->payload)) {
            $v = $e->get('tax_regime');
            if (null !== $v && !in_array($v, ['liberatoire', 'simplifie', 'reel'], true)) {
                throw new RejectEvent('Régime fiscal inconnu.');
            }
            $set['tax_regime'] = $v;
        }
        if (array_key_exists('locale', $e->payload)) {
            if (!in_array($e->get('locale'), ['fr', 'en'], true)) {
                throw new RejectEvent('Langue inconnue.');
            }
            $set['locale'] = $e->get('locale');
        }
        if ([] === $set) {
            return 0;
        }
        $set['updated_at'] = Clock::now();
        $this->db->update('shops', $set, ['id' => $e->shopId]);
        $shop = $this->db->fetchAssociative('SELECT * FROM shops WHERE id = ?', [$e->shopId]);
        if ('incomplete' === $shop['status'] && null !== $shop['address'] && null !== $shop['sector']) {
            $this->db->update('shops', ['status' => 'active'], ['id' => $e->shopId]);
        }
        $this->changes->snapshot($e->shopId, 'shop', 'shops', $e->shopId);

        return 0;
    }
}
