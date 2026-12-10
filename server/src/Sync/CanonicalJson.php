<?php

namespace App\Sync;

/**
 * JSON canonique, identique à celui de l'application mobile (mobile/lib/core/events/canonical_json.dart) :
 * clés triées à tous les niveaux, aucun espace, Unicode et barres obliques non échappés.
 * Les nombres sont des entiers ; les quantités décimales voyagent en texte (« 1.500 »).
 *
 * Les objets décodés (stdClass) restent des objets, même vides : « {} » et « [] » ne se confondent pas.
 */
final class CanonicalJson
{
    public static function encode(mixed $value): string
    {
        return json_encode(self::normalize($value), JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR);
    }

    /** Décode en conservant la distinction objet / liste. */
    public static function decode(string $json): mixed
    {
        return json_decode($json, false, 64, JSON_THROW_ON_ERROR);
    }

    private static function normalize(mixed $value): mixed
    {
        if ($value instanceof \stdClass) {
            $value = get_object_vars($value);
            ksort($value, SORT_STRING);

            return (object) array_map([self::class, 'normalize'], $value);
        }
        if (is_array($value)) {
            if ([] === $value || array_is_list($value)) {
                return array_map([self::class, 'normalize'], $value);
            }
            ksort($value, SORT_STRING);

            return (object) array_map([self::class, 'normalize'], $value);
        }
        if (is_float($value)) {
            throw new \InvalidArgumentException('Nombre décimal interdit dans un événement : utiliser du texte.');
        }

        return $value;
    }

    /** Convertit un objet décodé en tableau associatif (récursif), pour la lecture métier. */
    public static function toArray(mixed $value): mixed
    {
        if ($value instanceof \stdClass) {
            $value = get_object_vars($value);
        }
        if (is_array($value)) {
            return array_map([self::class, 'toArray'], $value);
        }

        return $value;
    }
}
