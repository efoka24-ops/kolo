<?php

namespace App\Http;

use Symfony\Component\HttpFoundation\Request;

/** Lecture et validation simple du corps JSON des requêtes. */
final class Json
{
    /** @return array<string, mixed> */
    public static function body(Request $request): array
    {
        $raw = $request->getContent();
        if ('' === $raw) {
            return [];
        }
        try {
            $data = json_decode($raw, true, 64, JSON_THROW_ON_ERROR);
        } catch (\JsonException) {
            throw new ApiException(400, 'invalid_json', 'Corps JSON illisible.');
        }
        if (!is_array($data)) {
            throw new ApiException(400, 'invalid_json', 'Un objet JSON est attendu.');
        }

        return $data;
    }

    public static function str(array $data, string $key, int $max = 255, bool $required = true): ?string
    {
        $v = $data[$key] ?? null;
        if (null === $v || '' === $v) {
            if ($required) {
                throw ApiException::invalid($key, sprintf('Le champ « %s » est obligatoire.', $key));
            }

            return null;
        }
        if (!is_string($v)) {
            throw ApiException::invalid($key, sprintf('Le champ « %s » doit être un texte.', $key));
        }
        $v = trim($v);
        if (mb_strlen($v) > $max) {
            throw ApiException::invalid($key, sprintf('Le champ « %s » est trop long.', $key));
        }

        return $v;
    }

    public static function email(array $data, string $key = 'email', bool $required = true): ?string
    {
        $v = self::str($data, $key, 190, $required);
        if (null !== $v && false === filter_var($v, FILTER_VALIDATE_EMAIL)) {
            throw ApiException::invalid($key, 'Adresse e-mail invalide.');
        }

        return null === $v ? null : mb_strtolower($v);
    }

    /** MSISDN camerounais : +237 suivi de 9 chiffres commençant par 2 ou 6. */
    public static function msisdn(array $data, string $key = 'msisdn', bool $required = true): ?string
    {
        $v = self::str($data, $key, 20, $required);
        if (null === $v) {
            return null;
        }
        $v = preg_replace('/[\s.-]/', '', $v);
        if (preg_match('/^(?:\+?237)?([26]\d{8})$/', (string) $v, $m)) {
            return '+237'.$m[1];
        }
        throw ApiException::invalid($key, 'Numéro camerounais invalide (+237 et 9 chiffres).');
    }

    public static function uuid(array $data, string $key, bool $required = true): ?string
    {
        $v = $data[$key] ?? null;
        if (null === $v && !$required) {
            return null;
        }
        if (!\App\Support\Ids::isUuid($v)) {
            throw ApiException::invalid($key, sprintf('Le champ « %s » doit être un identifiant UUID.', $key));
        }

        return $v;
    }

    public static function oneOf(array $data, string $key, array $allowed, ?string $default = null): string
    {
        $v = $data[$key] ?? $default;
        if (!in_array($v, $allowed, true)) {
            throw ApiException::invalid($key, sprintf('Valeur non autorisée pour « %s ».', $key));
        }

        return $v;
    }
}
