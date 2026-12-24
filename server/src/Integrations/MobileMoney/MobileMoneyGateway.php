<?php

namespace App\Integrations\MobileMoney;

/** Passerelle de mobile money (US16, FR-029). Kolo ne parle qu'à elle : jamais directement aux opérateurs. */
interface MobileMoneyGateway
{
    /** Clé et adresse présentes : la passerelle peut être appelée. */
    public function isConfigured(): bool;

    /** Demande un paiement USSD push sur [msisdn] ; [reference] = identifiant du paiement Kolo. */
    public function requestPayment(string $reference, string $msisdn, int $amount, string $customerMessage): GatewayResult;

    /** Statut d'une transaction connue de la passerelle. */
    public function status(string $transactionId): GatewayResult;

    /** Remboursement d'un paiement confirmé (FR-031) ; null tant que la passerelle ne le propose pas. */
    public function refund(string $transactionId, int $amount): ?GatewayResult;
}
