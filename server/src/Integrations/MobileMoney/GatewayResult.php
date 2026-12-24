<?php

namespace App\Integrations\MobileMoney;

/**
 * Réponse de la passerelle. « unknown » : pas de réponse ou erreur serveur, l'issue est indéterminée ;
 * on interroge le statut plus tard et on ne conclut jamais à l'échec (research.md §R8).
 */
final class GatewayResult
{
    public const PENDING = 'pending';
    public const CONFIRMED = 'confirmed';
    public const FAILED = 'failed';
    public const UNKNOWN = 'unknown';

    public function __construct(
        public readonly string $state,
        public readonly ?string $transactionId = null,
        public readonly ?string $operatorRef = null,
        public readonly ?string $message = null,
    ) {
    }
}
