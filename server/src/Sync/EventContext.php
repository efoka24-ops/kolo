<?php

namespace App\Sync;

/** Événement reçu d'un téléphone, prêt à être projeté. */
final class EventContext
{
    /** @param array<string, mixed> $payload */
    public function __construct(
        public readonly string $eventId,
        public readonly string $shopId,
        public readonly string $deviceId,
        public readonly int $deviceSeq,
        public readonly string $type,
        public readonly array $payload,
        public readonly string $userId,
        public readonly ?string $sessionId,
        public readonly string $occurredAt,
        public readonly ?string $role,
    ) {
    }

    public function get(string $key, mixed $default = null): mixed
    {
        return $this->payload[$key] ?? $default;
    }
}
