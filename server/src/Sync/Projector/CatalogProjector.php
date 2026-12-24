<?php

namespace App\Sync\Projector;

use App\Support\Qty;
use App\Sync\EventContext;
use App\Sync\RejectEvent;

/** Catégories et produits (FR-010 à FR-014). */
final class CatalogProjector extends BaseProjector
{
    protected const TYPES = ['category.upserted', 'product.created', 'product.updated', 'product.deactivated'];

    private const UNITS = ['piece', 'kg', 'l', 'pack'];

    public function project(EventContext $e): int
    {
        return match ($e->type) {
            'category.upserted' => $this->category($e),
            'product.deactivated' => $this->deactivate($e),
            default => $this->product($e, 'product.created' === $e->type),
        };
    }

    private function category(EventContext $e): int
    {
        $id = $this->uuid($e, 'category_id');
        $this->guardForeign('categories', $id, $e->shopId);
        $color = $e->get('color', '#3FAE7A');
        if (!is_string($color) || !preg_match('/^#[0-9A-Fa-f]{6}$/', $color)) {
            throw new RejectEvent('Couleur invalide.');
        }
        $row = [
            'name' => $this->text($e, 'name', 64),
            'color' => strtoupper($color),
            'is_food' => (bool) $e->get('is_food', false),
            'updated_at' => $e->occurredAt,
        ];
        if (false === $this->ownRow('categories', $id, $e->shopId)) {
            $this->db->insert('categories', ['id' => $id, 'shop_id' => $e->shopId] + $row, ['is_food' => 'boolean']);
        } else {
            $this->db->update('categories', $row, ['id' => $id], ['is_food' => 'boolean']);
        }
        $this->changes->snapshot($e->shopId, 'category', 'categories', $id);

        return 0;
    }

    private function product(EventContext $e, bool $create): int
    {
        $id = $this->uuid($e, 'product_id');
        $this->guardForeign('products', $id, $e->shopId);
        $existing = $this->ownRow('products', $id, $e->shopId);
        if ($create && false !== $existing) {
            throw new RejectEvent('Produit déjà créé.');
        }
        if (!$create && false === $existing) {
            throw new RejectEvent('Produit inconnu.');
        }

        $row = [];
        $has = fn (string $k): bool => $create || array_key_exists($k, $e->payload);
        if ($has('name')) {
            $row['name'] = $this->text($e, 'name', 120);
        }
        if ($has('sale_price')) {
            $row['sale_price'] = $this->amount($e->get('sale_price'), 'sale_price');
        }
        if ($has('category_id')) {
            $cat = $this->uuid($e, 'category_id', false);
            if (null !== $cat && false === $this->ownRow('categories', $cat, $e->shopId)) {
                throw new RejectEvent('Catégorie inconnue.');
            }
            $row['category_id'] = $cat;
        }
        if ($has('last_purchase_price')) {
            $v = $e->get('last_purchase_price');
            $row['last_purchase_price'] = null === $v ? null : $this->amount($v, 'last_purchase_price');
        }
        if ($has('unit')) {
            $unit = $e->get('unit', 'piece');
            if (!in_array($unit, self::UNITS, true)) {
                throw new RejectEvent('Unité inconnue.');
            }
            $row['unit'] = $unit;
        }
        if ($has('pack_size')) {
            $v = $e->get('pack_size');
            if (null !== $v && (!is_int($v) || $v < 2)) {
                throw new RejectEvent('Taille de lot invalide.');
            }
            $row['pack_size'] = $v;
        }
        if ($has('barcode')) {
            $v = $e->get('barcode');
            if (null !== $v && (!is_string($v) || !preg_match('/^[0-9A-Za-z\-]{4,64}$/', $v))) {
                throw new RejectEvent('Code-barres invalide.');
            }
            $row['barcode'] = $v;
        }
        if ($has('alert_threshold')) {
            $row['alert_threshold'] = Qty::fromMilli($this->qty($e->get('alert_threshold', '5.000'), 'alert_threshold'));
        }
        if ($has('expiry_date')) {
            $v = $e->get('expiry_date');
            if (null !== $v && (!is_string($v) || !preg_match('/^\d{4}-\d{2}-\d{2}$/', $v))) {
                throw new RejectEvent('Date de péremption invalide.');
            }
            $row['expiry_date'] = $v;
        }
        $row['updated_at'] = $e->occurredAt;

        $alerts = 0;
        if (null !== ($row['barcode'] ?? null)) {
            $dup = $this->db->fetchOne(
                'SELECT name FROM products WHERE shop_id = ? AND barcode = ? AND id <> ? AND active = ?',
                [$e->shopId, $row['barcode'], $id, true], [2 => 'string', 3 => 'boolean']
            );
            if (false !== $dup) {
                $this->alerts->raise($e->shopId, 'duplicate_barcode', sprintf(
                    'Le code-barres %s est utilisé par deux produits : « %s » et « %s ». À corriger dans le catalogue.',
                    $row['barcode'], $dup, $row['name'] ?? $existing['name']
                ), $id, 'manager', false);
                ++$alerts;
            }
        }

        if ($create) {
            $this->db->insert('products', ['id' => $id, 'shop_id' => $e->shopId, 'stock_qty' => '0.000', 'active' => true] + $row, ['active' => 'boolean']);
            $initial = $this->qty($e->get('initial_stock', '0.000'), 'initial_stock');
            if (0 !== $initial) {
                $this->moveStock($e, $id, 'initial', $initial, 'Stock initial', 'event', $e->eventId);
            }
            $alerts += $this->checkProductLimit($e);
        } else {
            $this->db->update('products', $row, ['id' => $id]);
        }
        $this->changes->snapshot($e->shopId, 'product', 'products', $id);

        return $alerts;
    }

    /**
     * Limite de produits de la taille d'abonnement (T107) : le produit est gardé (rien ne se perd hors ligne),
     * mais une alerte unique prévient le propriétaire et le back-office. Aucune limite si max_products est vide.
     */
    private function checkProductLimit(EventContext $e): int
    {
        $max = $this->db->fetchOne('SELECT p.max_products FROM shops s JOIN plans p ON p.code = s.plan_code WHERE s.id = ?', [$e->shopId]);
        if (false === $max || null === $max) {
            return 0;
        }
        $count = (int) $this->db->fetchOne('SELECT COUNT(*) FROM products WHERE shop_id = ? AND active = ?', [$e->shopId, true], [1 => 'boolean']);
        if ($count <= (int) $max || false !== $this->alerts->openFor($e->shopId, 'plan_limit', $e->shopId)) {
            return 0;
        }
        $this->alerts->raise($e->shopId, 'plan_limit', sprintf(
            'Limite de %d produits de l’abonnement dépassée (%d produits). Les produits sont gardés ; passer à une taille supérieure.',
            (int) $max, $count
        ), $e->shopId, 'owner', false);

        return 1;
    }

    private function deactivate(EventContext $e): int
    {
        $id = $this->uuid($e, 'product_id');
        if (false === $this->ownRow('products', $id, $e->shopId)) {
            throw new RejectEvent('Produit inconnu.');
        }
        $this->db->update('products', ['active' => false, 'updated_at' => $e->occurredAt], ['id' => $id], ['active' => 'boolean']);
        $this->changes->snapshot($e->shopId, 'product', 'products', $id);

        return 0;
    }
}
