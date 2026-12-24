<?php

namespace App\Controller\Api;

use App\Http\ApiAuth;
use App\Http\ApiException;
use App\Http\Json;
use App\Integrations\MobileMoney\MobileMoneyPayments;
use Symfony\Component\HttpFoundation\JsonResponse;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\Routing\Attribute\Route;

/** Paiement mobile money par USSD push (US16) : Kolo ne transmet que le numéro et le montant. */
#[Route('/api/v1/payments')]
final class PaymentController
{
    public function __construct(private readonly ApiAuth $auth, private readonly MobileMoneyPayments $payments)
    {
    }

    #[Route('/mobile-money', methods: ['POST'])]
    public function request(Request $request): JsonResponse
    {
        $ctx = $this->auth->require($request);
        $shopId = $ctx->requireShop();
        $body = Json::body($request);
        $amount = $body['amount'] ?? null;
        if (!is_int($amount) || $amount < 1 || $amount > 10_000_000) {
            throw ApiException::invalid('amount', 'Montant invalide.');
        }
        $p = $this->payments->request(
            $shopId, $ctx->deviceId, $ctx->userId,
            strtolower((string) Json::uuid($body, 'payment_id')), strtolower((string) Json::uuid($body, 'sale_id')),
            (string) Json::msisdn($body), $amount,
        );

        return new JsonResponse(MobileMoneyPayments::view($p), 202);
    }

    #[Route('/{paymentId}', methods: ['GET'])]
    public function status(Request $request, string $paymentId): JsonResponse
    {
        $ctx = $this->auth->require($request);
        $p = $this->payments->get(strtolower($paymentId));
        if ($p['shop_id'] !== $ctx->requireShop()) {
            throw new ApiException(404, 'not_found', 'Paiement inconnu.');
        }

        return new JsonResponse(MobileMoneyPayments::view($this->payments->refresh($p)));
    }
}
