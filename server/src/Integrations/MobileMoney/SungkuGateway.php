<?php

namespace App\Integrations\MobileMoney;

use Symfony\Contracts\HttpClient\Exception\ExceptionInterface;
use Symfony\Contracts\HttpClient\HttpClientInterface;

/**
 * Passerelle Sungku de TRU GROUP (« TRU GROUP Money »), research.md §R8 : en-tête X-Api-Key,
 * POST /deposits, GET /transactions/{id}. L'opérateur est déduit du numéro par Sungku.
 * PENDING, PROCESSING et NEEDS_ATTENTION restent en attente ; seul COMPLETED confirme ; FAILED échoue.
 * Délai 25 s : absence de réponse ou 5xx → issue indéterminée ; 4xx → refus certain.
 */
final class SungkuGateway implements MobileMoneyGateway
{
    private const TIMEOUT = 25;

    public function __construct(
        private readonly HttpClientInterface $http,
        private readonly string $baseUrl,
        private readonly string $apiKey,
    ) {
    }

    public function isConfigured(): bool
    {
        return '' !== trim($this->baseUrl) && '' !== trim($this->apiKey);
    }

    public function requestPayment(string $reference, string $msisdn, int $amount, string $customerMessage): GatewayResult
    {
        return $this->call('POST', '/deposits', [
            'amount' => (string) $amount,
            'currency' => 'XAF',
            'phoneNumber' => ltrim($msisdn, '+'),
            'reference' => $reference,
            'customerMessage' => mb_substr($customerMessage, 0, 100),
            'metadata' => ['source' => 'kolo'],
        ]);
    }

    public function status(string $transactionId): GatewayResult
    {
        return $this->call('GET', '/transactions/'.rawurlencode($transactionId));
    }

    public function refund(string $transactionId, int $amount): ?GatewayResult
    {
        return null; // pas encore d'appel de remboursement chez Sungku (à demander à l'équipe)
    }

    private function call(string $method, string $path, ?array $json = null): GatewayResult
    {
        if (!$this->isConfigured()) {
            return new GatewayResult(GatewayResult::UNKNOWN, message: 'Passerelle non configurée.');
        }
        try {
            $response = $this->http->request($method, rtrim($this->baseUrl, '/').$path, [
                'headers' => ['X-Api-Key' => $this->apiKey, 'Accept' => 'application/json'],
                'timeout' => self::TIMEOUT,
                'max_duration' => self::TIMEOUT,
            ] + (null === $json ? [] : ['json' => $json]));
            $code = $response->getStatusCode();
            $body = $response->toArray(false);
        } catch (ExceptionInterface|\JsonException) {
            return new GatewayResult(GatewayResult::UNKNOWN, message: 'Pas de réponse de la passerelle.');
        }
        if ($code >= 500) {
            return new GatewayResult(GatewayResult::UNKNOWN, message: 'Passerelle indisponible.');
        }
        $data = is_array($body['data'] ?? null) ? $body['data'] : $body;
        $id = self::str($data, ['id', 'transactionId', 'transaction_id']);
        if ($code >= 400) {
            return new GatewayResult(GatewayResult::FAILED, $id, message: self::str($body, ['message', 'error']) ?? 'Demande refusée.');
        }

        return new GatewayResult(self::state(self::str($data, ['status']) ?? 'PENDING'), $id, self::str($data, ['operatorReference', 'providerReference', 'operator_ref']));
    }

    /** Statut Sungku → statut Kolo. */
    public static function state(string $status): string
    {
        return match (strtoupper($status)) {
            'COMPLETED', 'SUCCESS', 'SUCCESSFUL' => GatewayResult::CONFIRMED,
            'FAILED', 'REJECTED', 'CANCELLED', 'EXPIRED' => GatewayResult::FAILED,
            default => GatewayResult::PENDING,
        };
    }

    /** @param list<string> $keys */
    public static function str(array $data, array $keys): ?string
    {
        foreach ($keys as $k) {
            if (isset($data[$k]) && (is_string($data[$k]) || is_int($data[$k])) && '' !== (string) $data[$k]) {
                return mb_substr((string) $data[$k], 0, 64);
            }
        }

        return null;
    }
}
