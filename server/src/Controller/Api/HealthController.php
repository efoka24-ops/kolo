<?php

namespace App\Controller\Api;

use App\Support\Clock;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\JsonResponse;
use Symfony\Component\Routing\Attribute\Route;

final class HealthController
{
    #[Route('/api/v1/health', methods: ['GET'])]
    public function __invoke(Connection $db): JsonResponse
    {
        try {
            $db->fetchOne('SELECT 1');
            $plans = (int) $db->fetchOne('SELECT COUNT(*) FROM plans');
            $dbOk = $plans > 0 ? 'ok' : 'empty';
        } catch (\Throwable) {
            $dbOk = 'down';
        }

        return new JsonResponse(
            ['status' => 'ok' === $dbOk ? 'ok' : 'degraded', 'db' => $dbOk, 'server_time' => Clock::now(), 'api' => 'v1'],
            'down' === $dbOk ? 503 : 200
        );
    }
}
