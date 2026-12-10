<?php

namespace App\Sync;

interface Projector
{
    public function supports(string $type): bool;

    /**
     * Applique l'événement aux tables de lecture. Renvoie le nombre d'alertes levées
     * (l'événement est alors marqué « flagged »). Lève RejectEvent si l'événement est invalide.
     */
    public function project(EventContext $event): int;
}
