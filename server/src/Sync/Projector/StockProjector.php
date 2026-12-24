<?php

namespace App\Sync\Projector;

use App\Support\Qty;
use App\Sync\EventContext;
use App\Sync\RejectEvent;

/**
 * stock.adjusted (FR-014, FR-015) : réception (in), sortie (out), correction d'inventaire (adjust)
 * ou écart constaté par un import CSV (import, T107),
 * toujours en écart signé et avec un motif. Un écart s'additionne : deux téléphones hors ligne ne s'écrasent pas.
 */
final class StockProjector extends BaseProjector
{
    protected const TYPES = ['stock.adjusted'];

    public function project(EventContext $e): int
    {
        $movementId = $this->uuid($e, 'movement_id');
        if (false !== $this->db->fetchOne('SELECT 1 FROM stock_movements WHERE id = ?', [$movementId])) {
            throw new RejectEvent('Mouvement déjà enregistré.');
        }
        $product = $this->ownRow('products', $this->uuid($e, 'product_id'), $e->shopId);
        if (false === $product) {
            throw new RejectEvent('Produit inconnu.');
        }
        $type = $e->get('type');
        $qty = $this->qty($e->get('qty'), 'qty');
        $ok = match ($type) {
            'in' => $qty > 0,
            'out' => $qty < 0,
            'adjust', 'import' => 0 !== $qty,
            default => false,
        };
        if (!$ok) {
            throw new RejectEvent('Type ou quantité de mouvement incohérents.');
        }
        $reason = $this->text($e, 'reason', 255);

        $this->moveStockWithId($e, $movementId, $product['id'], $type, $qty, $reason);
        if ('in' === $type && null !== $e->get('unit_cost')) {
            $this->db->update('products', ['last_purchase_price' => $this->amount($e->get('unit_cost'), 'unit_cost')], ['id' => $product['id']]);
        }
        $this->changes->snapshot($e->shopId, 'product', 'products', $product['id']);
        // Stock revenu à zéro ou plus : la survente est régularisée (T096).
        $now = Qty::toMilli((string) $this->db->fetchOne('SELECT stock_qty FROM products WHERE id = ?', [$product['id']]));
        $open = $this->alerts->openFor($e->shopId, 'oversell', $product['id']);
        if ($now >= 0 && false !== $open) {
            $this->alerts->close($e->shopId, $open);
        }

        return 0;
    }

    /** Comme moveStock, mais le mouvement garde l'identifiant donné par le téléphone. */
    private function moveStockWithId(EventContext $e, string $id, string $productId, string $type, int $delta, string $reason): void
    {
        $result = Qty::toMilli((string) $this->db->fetchOne('SELECT stock_qty FROM products WHERE id = ?', [$productId])) + $delta;
        $this->db->update('products', ['stock_qty' => Qty::fromMilli($result), 'updated_at' => $e->occurredAt], ['id' => $productId]);
        $this->db->insert('stock_movements', [
            'id' => $id, 'shop_id' => $e->shopId, 'product_id' => $productId, 'type' => $type,
            'qty' => Qty::fromMilli($delta), 'resulting_qty' => Qty::fromMilli($result), 'reason' => $reason,
            'user_id' => $e->userId, 'device_id' => $e->deviceId, 'ref_type' => 'event', 'ref_id' => $e->eventId,
            'occurred_at' => $e->occurredAt,
        ]);
    }
}
