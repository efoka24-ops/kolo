<?php

namespace App\Logging;

use Monolog\Attribute\AsMonologProcessor;
use Monolog\LogRecord;
use Monolog\Processor\ProcessorInterface;

/**
 * Constitution IV / T157 : aucune donnée personnelle dans les journaux techniques. Masque, dans le
 * message et le contexte de chaque entrée, les adresses e-mail, les numéros de téléphone et les
 * jetons (liens de mot de passe, d'export, d'invitation).
 */
#[AsMonologProcessor]
final class PersonalDataMasker implements ProcessorInterface
{
    private const PATTERNS = [
        '/[^\s<>"\'@,;:]+@[^\s<>"\',;:]+\.[a-z]{2,}/i' => '[e-mail]',
        '/(?<![0-9A-Za-z])(?:\+?237[\s.-]?)?[26](?:[\s.-]?\d){8}(?![0-9])/' => '[téléphone]',
        '/\b[0-9a-f]{40,}\b/i' => '[jeton]',
    ];

    public function __invoke(LogRecord $record): LogRecord
    {
        return $record->with(message: self::mask($record->message), context: self::maskAll($record->context), extra: self::maskAll($record->extra));
    }

    public static function mask(string $text): string
    {
        return (string) preg_replace(array_keys(self::PATTERNS), array_values(self::PATTERNS), $text);
    }

    private static function maskAll(array $data): array
    {
        array_walk_recursive($data, function (&$v): void {
            if (is_string($v)) {
                $v = self::mask($v);
            }
        });

        return $data;
    }
}
