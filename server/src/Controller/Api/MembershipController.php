<?php

namespace App\Controller\Api;

use App\Account\Challenges;
use App\Http\ApiAuth;
use App\Http\ApiException;
use App\Notification\NotificationChannel;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\JsonResponse;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\Routing\Attribute\Route;

/** Code d'activation d'un gérant ou caissier, affiché sur le téléphone du propriétaire (FR-005, US7). */
#[Route('/api/v1/memberships')]
final class MembershipController
{
    public function __construct(
        private readonly Connection $db,
        private readonly ApiAuth $auth,
        private readonly Challenges $challenges,
        private readonly NotificationChannel $notifier,
    ) {
    }

    #[Route('/{id}/activation-code', methods: ['POST'])]
    public function activationCode(Request $request, string $id): JsonResponse
    {
        $ctx = $this->auth->require($request);
        $shopId = $ctx->requireShop();
        if ('owner' !== $ctx->role) {
            throw new ApiException(403, 'owner_only', 'Seul le propriétaire peut donner un code d\'activation.');
        }
        $m = $this->db->fetchAssociative(
            'SELECT m.user_id, m.role, m.status, u.email, u.name, u.locale, s.name AS shop_name
               FROM memberships m JOIN users u ON u.id = m.user_id JOIN shops s ON s.id = m.shop_id
              WHERE m.id = ? AND m.shop_id = ?',
            [strtolower($id), $shopId]
        );
        if (false === $m || 'owner' === $m['role']) {
            throw new ApiException(404, 'member_unknown', 'Membre inconnu.');
        }
        if ('active' !== $m['status']) {
            throw new ApiException(409, 'member_disabled', 'Ce membre est désactivé.');
        }
        $first = false === $this->db->fetchOne("SELECT 1 FROM confirmation_codes WHERE user_id = ? AND purpose = 'activation'", [$m['user_id']]);
        $code = $this->challenges->createActivation($m['user_id']);
        if ($first && null !== $m['email']) {
            $this->notifier->send($m['email'], 'welcome', [
                'name' => $m['name'],
                'shop_name' => $m['shop_name'],
                'owner_name' => $this->db->fetchOne('SELECT name FROM users WHERE id = ?', [$ctx->userId]),
                'role_label' => 'manager' === $m['role'] ? ('en' === $m['locale'] ? 'manager' : 'gérant') : ('en' === $m['locale'] ? 'cashier' : 'caissier'),
            ], $m['locale'], $shopId);
        }

        return new JsonResponse(['channel' => 'owner_screen', 'code' => $code['code'], 'expires_in_s' => $code['expires_in_s']], 201);
    }
}
