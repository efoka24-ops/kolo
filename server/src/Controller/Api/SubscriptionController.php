<?php

namespace App\Controller\Api;

use App\Billing\SubscriptionService;
use App\Http\ApiAuth;
use Symfony\Component\HttpFoundation\JsonResponse;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\Routing\Attribute\Route;

/**
 * État de l'abonnement du commerce (spec 002) : « Mon abonnement » et « J'ai payé, vérifier ».
 * Ouvert à tous les membres, même quand l'accès est suspendu pour impayé ; seul le propriétaire
 * voit l'historique des paiements.
 */
#[Route('/api/v1/subscription')]
final class SubscriptionController
{
    public function __construct(
        private readonly ApiAuth $auth,
        private readonly SubscriptionService $subscriptions,
    ) {
    }

    #[Route('', methods: ['GET'])]
    public function show(Request $request): JsonResponse
    {
        $ctx = $this->auth->require($request);
        $shopId = $ctx->requireShop();

        return new JsonResponse($this->subscriptions->describe($shopId, 'owner' === $ctx->role));
    }
}
