<?php

namespace App\Tests\Api;

use App\Support\Ids;
use App\Tests\KoloTestCase;

/** Ajustements de stock (US11, FR-014, FR-015). */
final class StockTest extends KoloTestCase
{
    public function testReceptionLossAndInventoryAreTraced(): void
    {
        [$token, $owner, $device, $shop] = $this->owner();
        $product = Ids::new();
        $send = function (string $type, array $p, ?string $user = null) use ($token, $device, $shop, $owner): string {
            $r = $this->push($token, $device, [$this->event($device, $shop, $user ?? $owner, $type, $p)]);
            self::assertSame(200, $this->status(), json_encode($r));

            return $r['acks'][0]['status'];
        };
        $move = fn (string $type, string $qty, string $reason = 'Réception fournisseur', array $more = []) => $send('stock.adjusted',
            ['movement_id' => Ids::new(), 'product_id' => $product, 'type' => $type, 'qty' => $qty, 'reason' => $reason] + $more);
        $stock = fn () => $this->db->fetchOne('SELECT stock_qty FROM products WHERE id = ?', [$product]);

        self::assertSame('applied', $send('product.created', ['product_id' => $product, 'name' => 'Riz', 'sale_price' => 1000, 'unit' => 'kg', 'initial_stock' => '2.000']));
        self::assertSame('applied', $move('in', '24.500', 'Réception fournisseur', ['unit_cost' => 700]));
        self::assertSame(['26.500', 700], [$stock(), (int) $this->db->fetchOne('SELECT last_purchase_price FROM products WHERE id = ?', [$product])]);
        self::assertSame('applied', $move('out', '-1.500', 'Casse'));
        self::assertSame('applied', $move('adjust', '-5.000', 'Inventaire'));
        self::assertSame('20.000', $stock());

        $last = $this->db->fetchAssociative("SELECT * FROM stock_movements WHERE type = 'adjust'");
        self::assertSame(['-5.000', '20.000', 'Inventaire', $owner], [$last['qty'], $last['resulting_qty'], $last['reason'], $last['user_id']]);

        // Refus : sans motif, sens incohérent, quantité nulle, caissier.
        self::assertSame('rejected', $move('in', '3.000', ' '));
        self::assertSame('rejected', $move('in', '-3.000'));
        self::assertSame('rejected', $move('out', '3.000'));
        self::assertSame('rejected', $move('adjust', '0.000'));
        $bob = Ids::new();
        $send('membership.created', ['membership_id' => Ids::new(), 'user_id' => $bob, 'user_name' => 'Bob', 'user_msisdn' => '+237670000002', 'role' => 'cashier']);
        self::assertSame('rejected', $send('stock.adjusted', ['movement_id' => Ids::new(), 'product_id' => $product, 'type' => 'in', 'qty' => '1.000', 'reason' => 'x'], $bob));
        self::assertSame('20.000', $stock());

        // Le produit redescend aux autres téléphones avec son nouveau stock.
        self::assertStringContainsString('"stock_qty":"20.000"', json_encode($this->json('GET', '/api/v1/sync/pull?cursor=0&limit=500', [], $token)));
    }

    public function testCsvImportGapAndProductLimitOfTheSize(): void
    {
        [$token, $owner, $device, $shop] = $this->owner();
        $send = function (string $type, array $p) use ($token, $device, $shop, $owner): string {
            $r = $this->push($token, $device, [$this->event($device, $shop, $owner, $type, $p)]);
            self::assertSame(200, $this->status(), json_encode($r));

            return $r['acks'][0]['status'];
        };
        $product = Ids::new();
        self::assertSame('applied', $send('product.created', ['product_id' => $product, 'name' => 'Riz', 'sale_price' => 1000, 'initial_stock' => '10.000']));
        // Import CSV : l'écart de stock arrive comme un mouvement « import », dans les deux sens.
        self::assertSame('applied', $send('stock.adjusted', ['movement_id' => Ids::new(), 'product_id' => $product, 'type' => 'import', 'qty' => '5.000', 'reason' => 'Ajustement import']));
        self::assertSame('applied', $send('stock.adjusted', ['movement_id' => Ids::new(), 'product_id' => $product, 'type' => 'import', 'qty' => '-3.000', 'reason' => 'Ajustement import']));
        self::assertSame('rejected', $send('stock.adjusted', ['movement_id' => Ids::new(), 'product_id' => $product, 'type' => 'import', 'qty' => '0.000', 'reason' => 'Ajustement import']));
        self::assertSame('12.000', $this->db->fetchOne('SELECT stock_qty FROM products WHERE id = ?', [$product]));
        self::assertSame(2, (int) $this->db->fetchOne("SELECT COUNT(*) FROM stock_movements WHERE type = 'import'"));

        // Taille limitée à 3 produits : le 4e est gardé, une seule alerte au propriétaire.
        $plan = $this->db->fetchOne('SELECT plan_code FROM shops WHERE id = ?', [$shop]);
        $this->db->update('plans', ['max_products' => 3], ['code' => $plan]);
        foreach (['Sucre', 'Huile'] as $name) {
            self::assertSame('applied', $send('product.created', ['product_id' => Ids::new(), 'name' => $name, 'sale_price' => 500]));
        }
        self::assertSame('flagged', $send('product.created', ['product_id' => Ids::new(), 'name' => 'Savon', 'sale_price' => 300]));
        self::assertSame('applied', $send('product.created', ['product_id' => Ids::new(), 'name' => 'Lait', 'sale_price' => 2500]));
        self::assertSame(5, (int) $this->db->fetchOne('SELECT COUNT(*) FROM products WHERE shop_id = ?', [$shop]));
        $alert = $this->db->fetchAssociative("SELECT * FROM alerts WHERE type = 'plan_limit'");
        self::assertSame('owner', $alert['recipient_role']);
        self::assertStringContainsString('Limite de 3 produits', $alert['message']);
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM alerts WHERE type = 'plan_limit'"));
    }
}
