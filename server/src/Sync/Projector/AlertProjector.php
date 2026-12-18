<?php

namespace App\Sync\Projector;

use App\Sync\EventContext;
use App\Sync\RejectEvent;

/** alert.closed : le gérant a vu et traité l'alerte. Constater, puis clore : jamais supprimer. */
final class AlertProjector extends BaseProjector
{
    protected const TYPES = ['alert.closed'];

    public function project(EventContext $e): int
    {
        $id = $this->uuid($e, 'alert_id');
        if (false === $this->ownRow('alerts', $id, $e->shopId)) {
            throw new RejectEvent('Alerte inconnue.');
        }
        $this->alerts->close($e->shopId, $id);

        return 0;
    }
}
