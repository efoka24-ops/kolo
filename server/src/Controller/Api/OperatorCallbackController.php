<?php

namespace App\Controller\Api;

use App\Integrations\MobileMoney\MobileMoneyPayments;
use App\Integrations\MobileMoney\SungkuGateway;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\JsonResponse;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\Routing\Attribute\Route;

/**
 * Rappels signés de la passerelle Sungku : en-têtes x-apisungku-signature (« sha256= » + HMAC-SHA256
 * du secret sur « timestamp.corps brut ») et x-apisungku-timestamp, fenêtre de 5 minutes.
 */
final class OperatorCallbackController
{
    private const WINDOW = 300;

    public function __construct(
        private readonly Connection $db,
        private readonly MobileMoneyPayments $payments,
        private readonly string $sungkuWebhookSecret,
    ) {
    }

    #[Route('/api/v1/webhooks/sungku', methods: ['POST'])]
    public function sungku(Request $request): JsonResponse
    {
        $raw = $request->getContent();
        if (!self::verify($this->sungkuWebhookSecret, (string) $request->headers->get('x-apisungku-timestamp'), (string) $request->headers->get('x-apisungku-signature'), $raw, time())) {
            return new JsonResponse(['code' => 'bad_signature', 'message' => 'Signature invalide.'], 401);
        }
        try {
            $body = json_decode($raw, true, 32, JSON_THROW_ON_ERROR);
        } catch (\JsonException) {
            return new JsonResponse(['code' => 'invalid_json', 'message' => 'Corps illisible.'], 400);
        }
        $data = is_array($body['data'] ?? null) ? $body['data'] : (is_array($body) ? $body : []);
        $reference = SungkuGateway::str($data, ['reference', 'externalReference']);
        $tx = SungkuGateway::str($data, ['id', 'transactionId', 'transaction_id']);
        $p = null === $reference ? false : $this->db->fetchAssociative('SELECT * FROM mobile_money_payments WHERE id = ?', [strtolower($reference)]);
        if (false === $p && null !== $tx) {
            $p = $this->db->fetchAssociative('SELECT * FROM mobile_money_payments WHERE transaction_id = ?', [$tx]);
        }
        if (false === $p) {
            return new JsonResponse(['status' => 'ignored']); // inconnu : accusé quand même, pas de rejeu sans fin
        }
        $changed = $this->payments->settle($p, SungkuGateway::state(SungkuGateway::str($data, ['status']) ?? 'PENDING'),
            SungkuGateway::str($data, ['operatorReference', 'providerReference', 'operator_ref']), SungkuGateway::str($data, ['message', 'failureReason']));

        return new JsonResponse(['status' => $changed ? 'applied' : 'unchanged']);
    }

    public static function verify(string $secret, string $timestamp, string $signature, string $raw, int $now): bool
    {
        if ('' === $secret || !preg_match('/^\d{9,13}$/', $timestamp)) {
            return false;
        }
        $ts = (int) $timestamp;
        if ($ts > 9_999_999_999) {
            $ts = intdiv($ts, 1000); // horodatage en millisecondes
        }
        if (abs($now - $ts) > self::WINDOW) {
            return false;
        }
        $expected = 'sha256='.hash_hmac('sha256', $timestamp.'.'.$raw, $secret);

        return hash_equals($expected, trim($signature));
    }
}
