<?php

namespace App\Admin;

/**
 * Codes à 6 chiffres qui changent toutes les 30 secondes (RFC 6238, HMAC-SHA1), compatibles avec
 * Google Authenticator, Microsoft Authenticator, etc. Second facteur des agents du back-office.
 */
final class Totp
{
    private const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    public const PERIOD = 30;

    public static function newSecret(): string
    {
        return self::base32(random_bytes(20));
    }

    public static function code(string $secret, int $step, int $digits = 6): string
    {
        $mac = hash_hmac('sha1', pack('J', $step), self::unbase32($secret), true);
        $o = ord($mac[19]) & 0x0F;
        $n = ((ord($mac[$o]) & 0x7F) << 24) | (ord($mac[$o + 1]) << 16) | (ord($mac[$o + 2]) << 8) | ord($mac[$o + 3]);

        return str_pad((string) ($n % 10 ** $digits), $digits, '0', STR_PAD_LEFT);
    }

    public static function step(int $time): int
    {
        return intdiv($time, self::PERIOD);
    }

    /**
     * Renvoie le pas accepté (pour refuser qu'un même code serve deux fois), ou null.
     * Tolère un pas d'écart d'horloge de chaque côté.
     */
    public static function verify(string $secret, string $code, int $time, int $lastStep = 0): ?int
    {
        $code = preg_replace('/\s+/', '', $code) ?? '';
        if (!preg_match('/^\d{6}$/', $code)) {
            return null;
        }
        $now = self::step($time);
        foreach ([$now, $now - 1, $now + 1] as $s) {
            if ($s > $lastStep && hash_equals(self::code($secret, $s), $code)) {
                return $s;
            }
        }

        return null;
    }

    public static function uri(string $secret, string $account, string $issuer = 'Kolo TRU GROUP'): string
    {
        return sprintf('otpauth://totp/%s:%s?secret=%s&issuer=%s&period=%d&digits=6',
            rawurlencode($issuer), rawurlencode($account), $secret, rawurlencode($issuer), self::PERIOD);
    }

    public static function base32(string $bytes): string
    {
        $bits = '';
        foreach (str_split($bytes) as $c) {
            $bits .= str_pad(decbin(ord($c)), 8, '0', STR_PAD_LEFT);
        }
        $out = '';
        foreach (str_split($bits, 5) as $chunk) {
            $out .= self::ALPHABET[bindec(str_pad($chunk, 5, '0'))];
        }

        return $out;
    }

    public static function unbase32(string $s): string
    {
        $bits = '';
        foreach (str_split(strtoupper(rtrim($s, '='))) as $c) {
            $i = strpos(self::ALPHABET, $c);
            if (false === $i) {
                throw new \InvalidArgumentException('Clé TOTP invalide.');
            }
            $bits .= str_pad(decbin($i), 5, '0', STR_PAD_LEFT);
        }
        $out = '';
        foreach (str_split($bits, 8) as $byte) {
            if (8 === strlen($byte)) {
                $out .= chr(bindec($byte));
            }
        }

        return $out;
    }
}
