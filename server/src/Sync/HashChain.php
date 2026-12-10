<?php

namespace App\Sync;

/**
 * Empreinte chaînée d'un événement (constitution II).
 *
 * hash = SHA-256( prev_hash | event_id | device_id | device_seq | type | json_canonique(payload) )
 * Le premier événement d'un appareil part de 64 zéros.
 */
final class HashChain
{
    public const GENESIS = '0000000000000000000000000000000000000000000000000000000000000000';

    public static function compute(string $prevHash, string $eventId, string $deviceId, int $deviceSeq, string $type, mixed $payload): string
    {
        return hash('sha256', implode('|', [$prevHash, $eventId, $deviceId, (string) $deviceSeq, $type, CanonicalJson::encode($payload)]));
    }

    /** Chaîne d'audit serveur, par commerce. */
    public static function audit(string $prevHash, string $action, string $objectType, ?string $objectId, string $payloadJson): string
    {
        return hash('sha256', implode('|', [$prevHash, $action, $objectType, (string) $objectId, $payloadJson]));
    }
}
