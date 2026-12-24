<?php

namespace App\Controller\Api;

use App\Http\ApiAuth;
use App\Http\ApiException;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\JsonResponse;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\Routing\Attribute\Route;

/**
 * Onglet « Appareils » (T097) : les téléphones de la boutique, leur série de tickets et leur
 * dernière synchro. Réservé au propriétaire et au gérant. Ni numéro de téléphone ni empreinte de chaîne.
 */
#[Route('/api/v1/devices')]
final class DeviceController
{
    public function __construct(
        private readonly Connection $db,
        private readonly ApiAuth $auth,
    ) {
    }

    #[Route('', methods: ['GET'])]
    public function list(Request $request): JsonResponse
    {
        $ctx = $this->auth->require($request);
        $shopId = $ctx->requireShop();
        if (!\in_array($ctx->role, ['owner', 'manager'], true)) {
            throw new ApiException(403, 'forbidden', 'Réservé au propriétaire et au gérant.');
        }
        $rows = $this->db->fetchAllAssociative(
            "SELECT d.id, d.label, d.platform, d.app_version, d.series_prefix, d.series_status, d.series_closed_at, d.series_last_ticket, d.status,
                    d.last_seq_received, d.last_sync_at, d.created_at, u.name AS user_name,
                    (SELECT COUNT(*) FROM sales s WHERE s.device_id = d.id AND s.status <> 'reversal') AS tickets,
                    (SELECT MAX(s.ticket_no) FROM sales s WHERE s.device_id = d.id AND s.status <> 'reversal') AS last_ticket_no
               FROM devices d LEFT JOIN users u ON u.id = d.user_id
              WHERE d.shop_id = ?
              ORDER BY d.series_prefix, d.created_at",
            [$shopId]
        );

        return new JsonResponse(['devices' => array_map(fn (array $d) => [
            'device_id' => $d['id'],
            'this_phone' => $d['id'] === $ctx->deviceId,
            'label' => $d['label'],
            'platform' => $d['platform'],
            'app_version' => $d['app_version'],
            'user_name' => $d['user_name'],
            'series_prefix' => $d['series_prefix'],
            'series_status' => $d['series_status'],
            'series_closed_at' => $d['series_closed_at'],
            'series_last_ticket' => $d['series_last_ticket'],
            'status' => $d['status'],
            'last_seq' => (int) $d['last_seq_received'],
            'last_sync_at' => $d['last_sync_at'],
            'tickets' => (int) $d['tickets'],
            'last_ticket_no' => $d['last_ticket_no'],
        ], $rows)]);
    }
}
