<?php

namespace App\Sync;

use App\Support\Clock;
use Doctrine\DBAL\Connection;

/** Journal d'audit chaîné par commerce (FR-050) : chaque entrée référence l'empreinte de la précédente. */
final class AuditWriter
{
    public function __construct(private readonly Connection $db)
    {
    }

    public function write(string $shopId, string $action, string $objectType, ?string $objectId, mixed $payload, ?string $actorId, ?string $eventId = null): string
    {
        $prev = $this->db->fetchOne('SELECT hash FROM audit_entries WHERE shop_id = ? ORDER BY id DESC LIMIT 1', [$shopId]);
        $prev = false === $prev ? HashChain::GENESIS : (string) $prev;
        $json = CanonicalJson::encode($payload);
        $hash = HashChain::audit($prev, $action, $objectType, $objectId, $json);
        $this->db->insert('audit_entries', [
            'shop_id' => $shopId,
            'event_id' => $eventId,
            'actor_id' => $actorId,
            'action' => $action,
            'object_type' => $objectType,
            'object_id' => $objectId,
            'payload' => $json,
            'prev_hash' => $prev,
            'hash' => $hash,
            'created_at' => Clock::now(),
        ]);

        return $hash;
    }

    /** @return array{valid: bool, entries: int, broken_at: ?int} */
    public function verify(string $shopId): array
    {
        $prev = HashChain::GENESIS;
        $count = 0;
        foreach ($this->db->iterateAssociative('SELECT * FROM audit_entries WHERE shop_id = ? ORDER BY id', [$shopId]) as $row) {
            ++$count;
            $expected = HashChain::audit($prev, $row['action'], $row['object_type'], $row['object_id'], $row['payload']);
            if ($row['prev_hash'] !== $prev || $row['hash'] !== $expected) {
                return ['valid' => false, 'entries' => $count, 'broken_at' => (int) $row['id']];
            }
            $prev = $row['hash'];
        }

        return ['valid' => true, 'entries' => $count, 'broken_at' => null];
    }
}
