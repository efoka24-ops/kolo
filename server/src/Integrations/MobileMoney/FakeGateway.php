<?php

namespace App\Integrations\MobileMoney;

/**
 * Passerelle factice (tests) : n'appelle personne. Les numéros de test décident de l'issue :
 * …0001 refusé, …0002 sans réponse (issue indéterminée), les autres en attente puis confirmés par statut.
 */
final class FakeGateway implements MobileMoneyGateway
{
    /** @var array<string, string> état renvoyé par status() */
    public array $states = [];

    /** @var list<array{string, string, int}> */
    public array $requests = [];

    public function isConfigured(): bool
    {
        return true;
    }

    public function requestPayment(string $reference, string $msisdn, int $amount, string $customerMessage): GatewayResult
    {
        $this->requests[] = [$reference, $msisdn, $amount];

        return match (substr($msisdn, -4)) {
            '0001' => new GatewayResult(GatewayResult::FAILED, 'tx-'.$reference, message: 'Numéro sans compte mobile money.'),
            '0002' => new GatewayResult(GatewayResult::UNKNOWN, message: 'Pas de réponse de la passerelle.'),
            default => new GatewayResult(GatewayResult::PENDING, 'tx-'.$reference),
        };
    }

    public function status(string $transactionId): GatewayResult
    {
        $state = $this->states[$transactionId] ?? GatewayResult::PENDING;

        return new GatewayResult($state, $transactionId, GatewayResult::CONFIRMED === $state ? 'OP-'.substr($transactionId, -6) : null);
    }

    public function refund(string $transactionId, int $amount): ?GatewayResult
    {
        return null;
    }
}
