<?php

namespace App\Sync;

use App\Account\Devices;
use App\Http\ApiException;
use App\Http\AuthContext;
use App\Support\Clock;
use App\Support\Ids;
use Doctrine\DBAL\Connection;

/**
 * Réception d'un lot d'événements d'un téléphone (POST /api/v1/sync/push).
 *
 * Garanties (FR-047, SC-007, SC-009, constitution II) :
 *  - idempotence : un événement déjà reçu est accusé « duplicate », sans effet ;
 *  - ordre : device_seq doit suivre exactement le dernier reçu ; un trou suspend l'appareil (409) ;
 *  - intégrité : la chaîne d'empreintes de l'appareil doit être continue et exacte (409 sinon) ;
 *  - droits : un événement interdit au rôle est conservé au journal mais « rejected » ;
 *  - ce qui ne se voit qu'avec tous les téléphones (survente…) produit une alerte, jamais un refus.
 */
final class EventIngestor
{
    public const MAX_BATCH = 200;

    public function __construct(
        private readonly Connection $db,
        private readonly ProjectorRegistry $projectors,
        private readonly AuditWriter $audit,
        private readonly Alerts $alerts,
        private readonly Devices $devices,
    ) {
    }

    /**
     * @param list<array<string, mixed>> $events événements décodés (payload en objets stdClass)
     *
     * @return list<array{event_id: string, status: string, reason?: string}>
     */
    public function ingest(AuthContext $auth, array $events): array
    {
        $shopId = $auth->requireShop();
        if (count($events) > self::MAX_BATCH) {
            throw new ApiException(413, 'batch_too_large', sprintf('Au plus %d événements par envoi.', self::MAX_BATCH));
        }
        usort($events, static fn (array $a, array $b): int => ($a['device_seq'] ?? 0) <=> ($b['device_seq'] ?? 0));

        $acks = [];
        $this->db->beginTransaction();
        try {
            $device = $this->db->fetchAssociative('SELECT * FROM devices WHERE id = ?', [$auth->deviceId]);
            $lastSeq = (int) $device['last_seq_received'];
            $lastHash = (string) $device['last_hash'];

            foreach ($events as $raw) {
                $e = $this->validateEnvelope($raw, $shopId);

                if (false !== $this->db->fetchOne('SELECT 1 FROM events WHERE event_id = ?', [$e['event_id']])) {
                    $acks[] = ['event_id' => $e['event_id'], 'status' => 'duplicate'];
                    continue;
                }
                if ($e['device_seq'] <= $lastSeq) {
                    // Même numéro, autre identifiant : le téléphone a réécrit son journal.
                    $this->suspend($auth, $shopId, 'Numéro de séquence déjà utilisé par un autre événement.');
                    throw new ApiException(409, 'sequence_conflict', 'Séquence incohérente : ce téléphone est suspendu.');
                }
                if ($e['device_seq'] !== $lastSeq + 1) {
                    $this->suspend($auth, $shopId, sprintf('Événements manquants entre %d et %d.', $lastSeq, $e['device_seq']));
                    throw new ApiException(409, 'sequence_gap', sprintf('Événements manquants après le n° %d.', $lastSeq));
                }
                $expected = HashChain::compute($lastHash, $e['event_id'], $auth->deviceId, $e['device_seq'], $e['type'], $e['payload_obj']);
                if ($e['prev_hash'] !== $lastHash || $e['hash'] !== $expected) {
                    $this->suspend($auth, $shopId, sprintf('Empreinte invalide à l\'événement n° %d.', $e['device_seq']));
                    throw new ApiException(409, 'hash_mismatch', 'Chaîne d\'empreintes invalide : ce téléphone est suspendu.');
                }

                [$status, $reason] = $this->apply($auth, $shopId, $e);

                $this->db->insert('events', [
                    'event_id' => $e['event_id'],
                    'shop_id' => $shopId,
                    'device_id' => $auth->deviceId,
                    'device_seq' => $e['device_seq'],
                    'type' => $e['type'],
                    'payload' => CanonicalJson::encode($e['payload_obj']),
                    'user_id' => $e['user_id'],
                    'session_id' => $e['session_id'],
                    'occurred_at' => $e['occurred_at'],
                    'received_at' => Clock::now(),
                    'prev_hash' => $e['prev_hash'],
                    'hash' => $e['hash'],
                    'status' => $status,
                    'reason' => $reason,
                ]);
                $this->audit->write($shopId, $e['type'], 'event', $e['event_id'], $e['payload_obj'], $e['user_id'], $e['event_id']);

                $lastSeq = $e['device_seq'];
                $lastHash = $e['hash'];
                $ack = ['event_id' => $e['event_id'], 'status' => $status];
                if (null !== $reason) {
                    $ack['reason'] = $reason;
                }
                $acks[] = $ack;
            }

            $this->db->update('devices', [
                'last_seq_received' => $lastSeq,
                'last_hash' => $lastHash,
                'last_sync_at' => Clock::now(),
                'updated_at' => Clock::now(),
            ], ['id' => $auth->deviceId]);
            if ([] !== $acks) {
                $this->devices->reopenSeries($auth->deviceId);
            }
            $this->db->commit();
        } catch (\Throwable $t) {
            $this->db->rollBack();
            if ($t instanceof ApiException && 409 === $t->status) {
                // La suspension et l'alerte doivent survivre à l'annulation du lot.
                $this->persistSuspension($auth, $shopId, $t->getMessage());
            }
            throw $t;
        }

        return $acks;
    }

    /** @return array{0: string, 1: ?string} statut et motif */
    private function apply(AuthContext $auth, string $shopId, array $e): array
    {
        // Le rôle est celui de l'auteur de l'événement dans ce commerce (plusieurs personnes par téléphone).
        $role = $this->db->fetchOne("SELECT role FROM memberships WHERE user_id = ? AND shop_id = ? AND status = 'active'", [$e['user_id'], $shopId]);
        $role = false === $role ? null : (string) $role;

        if (!RoleMatrix::knows($e['type'])) {
            return ['rejected', 'Type d\'événement inconnu.'];
        }
        if (!RoleMatrix::allows($e['type'], $role)) {
            return ['rejected', 'Action non autorisée pour ce rôle.'];
        }
        // L'équipe ne se gère que depuis le téléphone où le propriétaire s'est lui-même connecté :
        // l'auteur inscrit dans l'événement ne suffit pas, un autre téléphone pourrait l'usurper.
        if (str_starts_with($e['type'], 'membership.') && $e['user_id'] !== $auth->userId) {
            return ['rejected', 'Action réservée au téléphone du propriétaire.'];
        }
        $projector = $this->projectors->for($e['type']);
        if (null === $projector) {
            return ['rejected', 'Type d\'événement non pris en charge.'];
        }

        $ctx = new EventContext(
            $e['event_id'], $shopId, $auth->deviceId, $e['device_seq'], $e['type'],
            CanonicalJson::toArray($e['payload_obj']), $e['user_id'], $e['session_id'], $e['occurred_at'], $role
        );
        $this->db->createSavepoint('kolo_event');
        try {
            $alerts = $projector->project($ctx);
            $this->db->releaseSavepoint('kolo_event');
        } catch (RejectEvent $r) {
            $this->db->rollbackSavepoint('kolo_event');

            return ['rejected', mb_substr($r->getMessage(), 0, 250)];
        }

        return $alerts > 0 ? ['flagged', null] : ['applied', null];
    }

    private function validateEnvelope(mixed $raw, string $shopId): array
    {
        if (!is_array($raw)) {
            throw new ApiException(422, 'invalid_event', 'Événement mal formé.');
        }
        foreach (['event_id', 'user_id'] as $k) {
            if (!Ids::isUuid($raw[$k] ?? null)) {
                throw new ApiException(422, 'invalid_event', sprintf('Champ « %s » invalide.', $k));
            }
        }
        if (($raw['shop_id'] ?? null) !== $shopId) {
            throw new ApiException(422, 'invalid_event', 'Événement d\'un autre commerce.');
        }
        if (!is_int($raw['device_seq'] ?? null) || $raw['device_seq'] < 1) {
            throw new ApiException(422, 'invalid_event', 'Champ « device_seq » invalide.');
        }
        if (!is_string($raw['type'] ?? null) || !preg_match('/^[a-z_]+\.[a-z_]+$/', $raw['type'])) {
            throw new ApiException(422, 'invalid_event', 'Champ « type » invalide.');
        }
        foreach (['prev_hash', 'hash'] as $k) {
            if (!is_string($raw[$k] ?? null) || !preg_match('/^[0-9a-f]{64}$/', $raw[$k])) {
                throw new ApiException(422, 'invalid_event', sprintf('Champ « %s » invalide.', $k));
            }
        }
        if (!is_string($raw['occurred_at'] ?? null)) {
            throw new ApiException(422, 'invalid_event', 'Champ « occurred_at » invalide.');
        }
        if (!($raw['payload'] ?? null) instanceof \stdClass) {
            throw new ApiException(422, 'invalid_event', 'Champ « payload » invalide.');
        }
        $session = $raw['session_id'] ?? null;

        return [
            'event_id' => $raw['event_id'],
            'device_seq' => $raw['device_seq'],
            'type' => $raw['type'],
            'user_id' => $raw['user_id'],
            'session_id' => Ids::isUuid($session) ? $session : null,
            'occurred_at' => mb_substr($raw['occurred_at'], 0, 32),
            'prev_hash' => $raw['prev_hash'],
            'hash' => $raw['hash'],
            'payload_obj' => $raw['payload'],
        ];
    }

    private ?string $pendingSuspension = null;

    private function suspend(AuthContext $auth, string $shopId, string $reason): void
    {
        $this->pendingSuspension = $reason;
    }

    private function persistSuspension(AuthContext $auth, string $shopId, string $message): void
    {
        $reason = $this->pendingSuspension ?? $message;
        $this->pendingSuspension = null;
        $this->db->update('devices', ['status' => 'suspended', 'updated_at' => Clock::now()], ['id' => $auth->deviceId]);
        $label = $this->db->fetchOne('SELECT label FROM devices WHERE id = ?', [$auth->deviceId]);
        $this->alerts->raise(
            $shopId,
            'device_suspended',
            sprintf('Téléphone « %s » suspendu à la synchronisation : %s À vérifier avant de le réactiver.', $label ?: 'sans nom', $reason),
            $auth->deviceId,
            'owner'
        );
    }
}
