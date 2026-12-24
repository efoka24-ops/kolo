<?php

namespace App\Controller\Api;

use App\Billing\SubscriptionReminders;
use App\Http\ApiAuth;
use App\Http\ApiException;
use App\Integrations\MobileMoney\MobileMoneyPayments;
use App\Ops\Scheduler;
use App\Support\Clock;
use App\Sync\CanonicalJson;
use App\Sync\ChangeLog;
use App\Sync\EventIngestor;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\JsonResponse;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\Routing\Attribute\Route;

/** Synchronisation par événements (FR-045 à FR-049). */
#[Route('/api/v1/sync')]
final class SyncController
{
    public function __construct(
        private readonly ApiAuth $auth,
        private readonly EventIngestor $ingestor,
        private readonly ChangeLog $changes,
        private readonly Connection $db,
        private readonly SubscriptionReminders $reminders,
        private readonly Scheduler $scheduler,
        private readonly MobileMoneyPayments $mobileMoney,
    ) {
    }

    #[Route('/push', methods: ['POST'])]
    public function push(Request $request): JsonResponse
    {
        $ctx = $this->auth->require($request);
        try {
            $body = CanonicalJson::decode($request->getContent());
        } catch (\Throwable) {
            throw new ApiException(400, 'invalid_json', 'Corps JSON illisible.');
        }
        if (!$body instanceof \stdClass || !isset($body->events) || !is_array($body->events)) {
            throw new ApiException(422, 'invalid_batch', 'Liste « events » attendue.');
        }
        if (($body->device_id ?? null) !== $ctx->deviceId) {
            throw new ApiException(403, 'device_mismatch', 'Ce lot ne vient pas de ce téléphone.');
        }
        // Enveloppe en tableau, payload conservé en objet pour recalculer l'empreinte à l'identique.
        $events = array_map(static function (mixed $e): mixed {
            if (!$e instanceof \stdClass) {
                return $e;
            }
            $arr = get_object_vars($e);

            return $arr;
        }, $body->events);

        return new JsonResponse(['acks' => $this->ingestor->ingest($ctx, $events), 'server_time' => Clock::now()]);
    }

    #[Route('/pull', methods: ['GET'])]
    public function pull(Request $request): JsonResponse
    {
        $ctx = $this->auth->require($request);
        $shopId = $ctx->requireShop();
        $cursor = $request->query->get('cursor', '0');
        if (!preg_match('/^\d{1,18}$/', (string) $cursor)) {
            throw ApiException::invalid('cursor', 'Curseur invalide.');
        }
        $limit = max(1, min(1000, (int) $request->query->get('limit', '500')));
        $changes = $this->changes->since($shopId, (int) $cursor, $limit);
        // Un téléphone qui ne fait que recevoir est aussi « synchronisé » (onglet Appareils).
        $this->db->update('devices', ['last_sync_at' => Clock::now()], ['id' => $ctx->deviceId]);
        try {
            $this->reminders->run($shopId); // rappels d'échéance « au passage » (spec 002)
            $this->scheduler->tick(); // tâches périodiques, au plus une fois par heure (T026)
        } catch (\Throwable) {
            // un rappel en échec ne gêne jamais la synchro
        }

        // Fonctions ouvertes par le serveur : le téléphone grise ce qui ne l'est pas.
        return new JsonResponse($changes + ['server_time' => Clock::now(), 'features' => ['mobile_money' => $this->mobileMoney->available()]]);
    }
}
