<?php

namespace App\Support;

use App\Http\ApiException;

/**
 * Quantités à 3 décimales (kg, l…) manipulées en millièmes entiers : aucune erreur d'arrondi.
 * Format d'échange : texte « 12.500 », « -2.000 ».
 */
final class Qty
{
    public static function toMilli(mixed $value, string $field = 'qty'): int
    {
        if (is_int($value)) {
            return $value * 1000;
        }
        if (!is_string($value) || !preg_match('/^(-?)(\d{1,9})(?:\.(\d{1,3}))?$/', $value, $m)) {
            throw ApiException::invalid($field, 'Quantité invalide (ex. « 1.500 »).');
        }
        $milli = (int) $m[2] * 1000 + (int) str_pad($m[3] ?? '', 3, '0');

        return '-' === $m[1] ? -$milli : $milli;
    }

    /** Pour un message : « 2 », « 1,5 ». */
    public static function display(int $milli): string
    {
        return str_replace('.', ',', rtrim(rtrim(self::fromMilli($milli), '0'), '.'));
    }

    public static function fromMilli(int $milli): string
    {
        $sign = $milli < 0 ? '-' : '';
        $abs = abs($milli);

        return sprintf('%s%d.%03d', $sign, intdiv($abs, 1000), $abs % 1000);
    }
}
