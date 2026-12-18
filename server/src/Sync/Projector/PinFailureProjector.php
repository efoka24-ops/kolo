<?php

namespace App\Sync\Projector;

use App\Support\Rules;
use App\Sync\EventContext;
use App\Sync\RejectEvent;

/** PIN erronés (FR-008) : alerte au propriétaire au 10e échec cumulé, puis tous les 10 (réglable). Le PIN n'est jamais transmis. */
final class PinFailureProjector extends BaseProjector
{
    protected const TYPES = ['pin.failed'];

    public function project(EventContext $e): int
    {
        $userId = $this->uuid($e, 'user_id');
        $count = $e->get('count');
        if (!is_int($count) || $count < 1) {
            throw new RejectEvent('Nombre d\'essais invalide.');
        }
        if (0 !== $count % Rules::value($this->db, 'pin_alert_every')) {
            return 0;
        }
        $name = $this->db->fetchOne('SELECT u.name FROM memberships m JOIN users u ON u.id = m.user_id WHERE m.user_id = ? AND m.shop_id = ?', [$userId, $e->shopId]);
        if (false === $name) {
            throw new RejectEvent('Membre inconnu.');
        }
        $label = $this->db->fetchOne('SELECT label FROM devices WHERE id = ?', [$e->deviceId]);
        $this->alerts->raise($e->shopId, 'pin_failures', sprintf(
            '%d codes PIN erronés pour %s sur le téléphone « %s ». C\'est peut-être un simple oubli : vérifie avec la personne.',
            $count, $name, $label ?: 'sans nom'
        ), $userId, 'owner');

        return 1;
    }
}
