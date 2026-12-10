<?php

namespace App\Support;

use Symfony\Component\Uid\Uuid;

final class Ids
{
    public static function new(): string
    {
        return Uuid::v4()->toRfc4122();
    }

    public static function isUuid(mixed $value): bool
    {
        return is_string($value) && 1 === preg_match('/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/', $value);
    }

    /** Empreinte non réversible d'une donnée personnelle, pour les journaux techniques. */
    public static function hashPersonal(string $value): string
    {
        return hash('sha256', 'kolo|'.mb_strtolower(trim($value)));
    }
}
