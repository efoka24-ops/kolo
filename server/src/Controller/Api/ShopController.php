<?php

namespace App\Controller\Api;

use App\Account\Devices;
use App\Account\Sessions;
use App\Http\ApiAuth;
use App\Http\ApiException;
use App\Http\Json;
use App\Support\Clock;
use App\Support\Ids;
use App\Sync\AuditWriter;
use App\Sync\ChangeLog;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\JsonResponse;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\Routing\Attribute\Route;

/** Création du commerce (US2, FR-007 à FR-009) et état du compte. */
#[Route('/api/v1')]
final class ShopController
{
    public function __construct(
        private readonly Connection $db,
        private readonly ApiAuth $auth,
        private readonly Devices $devices,
        private readonly Sessions $sessions,
        private readonly ChangeLog $changes,
        private readonly AuditWriter $audit,
    ) {
    }

    #[Route('/shops', methods: ['POST'])]
    public function create(Request $request): JsonResponse
    {
        $ctx = $this->auth->require($request);
        $body = Json::body($request);
        $shopId = strtolower((string) Json::uuid($body, 'shop_id'));
        $row = [
            'name' => Json::str($body, 'name', 120),
            'address' => Json::str($body, 'address', 255, false),
            'rccm' => Json::str($body, 'rccm', 64, false),
            'niu' => Json::str($body, 'niu', 64, false),
            'sector' => Json::str($body, 'sector', 64),
            'tax_regime' => isset($body['tax_regime']) ? Json::oneOf($body, 'tax_regime', ['liberatoire', 'simplifie', 'reel']) : null,
            'locale' => Json::oneOf($body, 'locale', ['fr', 'en'], 'fr'),
        ];

        $existing = $this->db->fetchAssociative('SELECT * FROM shops WHERE id = ?', [$shopId]);
        if (false !== $existing) {
            if ($existing['owner_id'] !== $ctx->userId) {
                throw new ApiException(409, 'shop_exists', 'Identifiant de commerce déjà utilisé.');
            }

            return $this->created($existing['id'], $ctx->deviceId, 200); // relance idempotente
        }
        if (null !== $ctx->shopId) {
            throw new ApiException(409, 'device_has_shop', 'Ce téléphone est déjà rattaché à un commerce.');
        }
        $owned = $this->db->fetchAllAssociative('SELECT plan_code FROM shops WHERE owner_id = ?', [$ctx->userId]);
        if ([] !== $owned && !in_array('premium', array_column($owned, 'plan_code'), true)) {
            throw new ApiException(403, 'plan_limit', 'Plusieurs commerces : réservé au palier Premium.');
        }

        $now = Clock::now();
        $this->db->beginTransaction();
        try {
            $status = null !== $row['address'] ? 'active' : 'incomplete';
            $this->db->insert('shops', ['id' => $shopId, 'owner_id' => $ctx->userId, 'status' => $status, 'plan_code' => 'basique', 'created_at' => $now] + $row);
            $membershipId = Ids::new();
            $this->db->insert('memberships', [
                'id' => $membershipId, 'user_id' => $ctx->userId, 'shop_id' => $shopId, 'role' => 'owner',
                'can_cancel_sales' => true, 'status' => 'active', 'created_at' => $now,
            ], ['can_cancel_sales' => 'boolean']);
            $customerId = Ids::new();
            $this->db->insert('customers', [
                'id' => $customerId, 'shop_id' => $shopId, 'name' => 'Client divers', 'credit_limit' => 0,
                'balance' => 0, 'points' => 0, 'is_default' => true, 'updated_at' => $now,
            ], ['is_default' => 'boolean']);
            $this->devices->attachToShop($ctx->deviceId, $shopId);
            $this->changes->snapshot($shopId, 'shop', 'shops', $shopId);
            $this->changes->membership($shopId, $membershipId);
            $this->changes->snapshot($shopId, 'customer', 'customers', $customerId);
            $this->audit->write($shopId, 'shop.created', 'shop', $shopId, $row, $ctx->userId);
            $this->db->commit();
        } catch (\Throwable $t) {
            $this->db->rollBack();
            throw $t;
        }

        return $this->created($shopId, $ctx->deviceId, 201);
    }

    #[Route('/me', methods: ['GET'])]
    public function me(Request $request): JsonResponse
    {
        $ctx = $this->auth->require($request);
        $data = $this->sessions->describe($ctx->userId, '', $ctx->deviceId);
        unset($data['token']);

        return new JsonResponse($data);
    }

    private function created(string $shopId, string $deviceId, int $status): JsonResponse
    {
        $shop = $this->db->fetchAssociative('SELECT status FROM shops WHERE id = ?', [$shopId]);

        return new JsonResponse([
            'shop_id' => $shopId,
            'status' => $shop['status'],
            'series_prefix' => $this->db->fetchOne('SELECT series_prefix FROM devices WHERE id = ?', [$deviceId]),
            'default_customer_id' => $this->db->fetchOne('SELECT id FROM customers WHERE shop_id = ? AND is_default = ?', [$shopId, true], [1 => 'string', 2 => 'boolean']),
        ], $status);
    }
}
