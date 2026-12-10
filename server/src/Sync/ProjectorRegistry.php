<?php

namespace App\Sync;

final class ProjectorRegistry
{
    /** @param iterable<Projector> $projectors */
    public function __construct(private readonly iterable $projectors)
    {
    }

    public function for(string $type): ?Projector
    {
        foreach ($this->projectors as $p) {
            if ($p->supports($type)) {
                return $p;
            }
        }

        return null;
    }
}
