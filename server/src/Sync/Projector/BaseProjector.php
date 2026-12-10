<?php

namespace App\Sync\Projector;

use App\Http\ApiException;
use App\Support\Ids;
use App\Support\Qty;
use App\Sync\Alerts;
use App\Sync\ChangeLog;
use App\Sync\EventContext;
use App\Sync\Projector;
use App\Sync\RejectEvent;
use Doctrine\DBAL\Connection;

/** Outils communs aux projecteurs : lecture validée du payload, journal des changements, alertes. */
abstract class BaseProjector implements Projector
{
    /** @var list<string> */
    protected const TYPES = [];

    public function __construct(
        protected readonly Connection $db,
        protected readonly ChangeLog $changes,
        protected readonly Alerts $alerts,
    ) {
    }

    public function supports(string $type): bool
    {
        return in_array($type, static::TYPES, true);
    }

    protected function uuid(EventContext $e, string $key, bool $required = true): ?string
    {
        $v = $e->get($key);
        if (null === $v && !$required) {
            return null;
        }
        if (!Ids::isUuid($v)) {
            throw new RejectEvent(sprintf('Champ « %s » invalide.', $key));
        }

        return strtolower($v);
    }

    protected function text(EventContext $e, string $key, int $max, bool $required = true): ?string
    {
        $v = $e->get($key);
        if (null === $v && !$required) {
            return null;
        }
        if (!is_string($v) || '' === trim($v) && $required) {
            throw new RejectEvent(sprintf('Champ « %s » obligatoire.', $key));
        }
        $v = trim($v);

        return '' === $v ? null : mb_substr($v, 0, $max);
    }

    protected function amount(mixed $v, string $key, bool $allowNegative = false): int
    {
        if (!is_int($v) || (!$allowNegative && $v < 0) || abs($v) > 999_999_999_999) {
            throw new RejectEvent(sprintf('Montant « %s » invalide (entier FCFA).', $key));
        }

        return $v;
    }

    protected function qty(mixed $v, string $key): int
    {
        try {
            return Qty::toMilli($v, $key);
        } catch (ApiException) {
            throw new RejectEvent(sprintf('Quantité « %s » invalide.', $key));
        }
    }

    /** Ligne de la table appartenant à ce commerce, ou false. */
    protected function ownRow(string $table, string $id, string $shopId): array|false
    {
        return $this->db->fetchAssociative(sprintf('SELECT * FROM %s WHERE id = ? AND shop_id = ?', $table), [$id, $shopId]);
    }

    /** Refuse un identifiant déjà pris par un autre commerce (isolation, constitution IV). */
    protected function guardForeign(string $table, string $id, string $shopId): void
    {
        $other = $this->db->fetchOne(sprintf('SELECT shop_id FROM %s WHERE id = ?', $table), [$id]);
        if (false !== $other && $other !== $shopId) {
            throw new RejectEvent('Identifiant déjà utilisé.');
        }
    }

    /** Ajoute (ou retire) une quantité au stock et trace le mouvement. Renvoie le stock résultant en millièmes. */
    protected function moveStock(EventContext $e, string $productId, string $type, int $deltaMilli, ?string $reason, ?string $refType, ?string $refId): int
    {
        $current = Qty::toMilli((string) $this->db->fetchOne('SELECT stock_qty FROM products WHERE id = ?', [$productId]));
        $result = $current + $deltaMilli;
        $this->db->update('products', ['stock_qty' => Qty::fromMilli($result), 'updated_at' => $e->occurredAt], ['id' => $productId]);
        $this->db->insert('stock_movements', [
            'id' => Ids::new(),
            'shop_id' => $e->shopId,
            'product_id' => $productId,
            'type' => $type,
            'qty' => Qty::fromMilli($deltaMilli),
            'resulting_qty' => Qty::fromMilli($result),
            'reason' => $reason,
            'user_id' => $e->userId,
            'device_id' => $e->deviceId,
            'ref_type' => $refType,
            'ref_id' => $refId,
            'occurred_at' => $e->occurredAt,
        ]);

        return $result;
    }
}
