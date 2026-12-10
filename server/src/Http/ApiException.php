<?php

namespace App\Http;

/** Erreur d'API au format du contrat : { code, message, field? }. */
final class ApiException extends \RuntimeException
{
    public function __construct(
        public readonly int $status,
        public readonly string $errorCode,
        string $message,
        public readonly ?string $field = null,
    ) {
        parent::__construct($message);
    }

    public static function invalid(string $field, string $message): self
    {
        return new self(422, 'invalid_'.$field, $message, $field);
    }
}
