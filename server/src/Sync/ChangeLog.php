<?php

namespace App\Sync;

use App\Support\Clock;
use Doctrine\DBAL\Connection;

/**
 * Changements à redescendre aux téléphones du commerce (GET /sync/pull).
 * Le curseur est l'identifiant croissant de la ligne.
 */
final class ChangeLog
{
    public const ENTITIES = ['shop', 'plan', 'membership', 'device', 'category', 'product', 'discount', 'customer', 'loyalty_settings', 'alert', 'cash_session', 'sale'];

    public function __construct(private readonly Connection $db)
    {
    }

    public function record(string $shopId, string $entity, string $entityId, array $data, string $op = 'upsert'): void
    {
        $this->db->insert('change_log', [
            'shop_id' => $shopId,
            'entity' => $entity,
            'entity_id' => $entityId,
            'op' => $op,
            'data' => json_encode($data, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR),
            'created_at' => Clock::now(),
        ]);
    }

    /** Enregistre l'état courant d'une ligne de table. */
    public function snapshot(string $shopId, string $entity, string $table, string $id): void
    {
        $row = $this->db->fetchAssociative(sprintf('SELECT * FROM %s WHERE id = ?', $table), [$id]);
        if (false !== $row) {
            $this->record($shopId, $entity, $id, $row);
        }
    }

    /** Membre de l'équipe : le nom, mais jamais le numéro ni l'e-mail (tous les téléphones du commerce le reçoivent). */
    public function membership(string $shopId, string $id): void
    {
        $row = $this->db->fetchAssociative(
            'SELECT m.id, m.user_id, m.shop_id, m.role, m.can_cancel_sales, m.status, u.name
               FROM memberships m JOIN users u ON u.id = m.user_id WHERE m.id = ? AND m.shop_id = ?',
            [$id, $shopId]
        );
        if (false !== $row) {
            $this->record($shopId, 'membership', $id, $row);
        }
    }

    /** @return array{changes: list<array>, next_cursor: string, has_more: bool} */
    public function since(string $shopId, int $cursor, int $limit): array
    {
        $rows = $this->db->fetchAllAssociative(
            sprintf('SELECT id, entity, entity_id, op, data FROM change_log WHERE shop_id = ? AND id > ? ORDER BY id LIMIT %d', $limit + 1),
            [$shopId, $cursor]
        );
        $hasMore = count($rows) > $limit;
        $rows = array_slice($rows, 0, $limit);
        $changes = array_map(static fn (array $r): array => [
            'entity' => $r['entity'],
            'id' => $r['entity_id'],
            'op' => $r['op'],
            'data' => json_decode($r['data'], true),
        ], $rows);
        $last = [] === $rows ? $cursor : (int) end($rows)['id'];

        return ['changes' => $changes, 'next_cursor' => (string) $last, 'has_more' => $hasMore];
    }
}
