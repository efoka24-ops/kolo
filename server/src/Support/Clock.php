<?php

namespace App\Support;

/** Horodatages UTC au format ISO 8601 avec millisecondes, comparables comme du texte. */
final class Clock
{
    public static function now(): string
    {
        return (new \DateTimeImmutable('now', new \DateTimeZone('UTC')))->format('Y-m-d\TH:i:s.v\Z');
    }

    public static function inSeconds(int $seconds): string
    {
        return (new \DateTimeImmutable('now', new \DateTimeZone('UTC')))->modify(sprintf('%+d seconds', $seconds))->format('Y-m-d\TH:i:s.v\Z');
    }
}
