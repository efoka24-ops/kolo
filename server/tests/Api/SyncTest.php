<?php

namespace App\Tests\Api;

use App\Support\Ids;
use App\Tests\KoloTestCase;

/** Synchronisation : idempotence, ordre, chaîne d'empreintes, droits, alertes (SC-007, SC-009). */
final class SyncTest extends KoloTestCase
{
    private string $token;
    private string $userId;
    private string $deviceId;
    private string $shopId;
    private string $customerId;

    protected function setUp(): void
    {
        parent::setUp();
        [$this->token, $this->userId, $this->deviceId, $this->shopId, $this->customerId] = $this->owner();
    }

    private function e(string $type, array $payload, ?string $session = null): array
    {
        return $this->event($this->deviceId, $this->shopId, $this->userId, $type, $payload, $session);
    }

    /** Catalogue + session + vente : renvoie [events, productId, sessionId]. */
    private function dayOfTrade(string $initialStock = '10.000', string $qty = '2.000', bool $withSale = true): array
    {
        $cat = Ids::new();
        $product = Ids::new();
        $session = Ids::new();
        $events = [
            $this->e('category.upserted', ['category_id' => $cat, 'name' => 'Boissons', 'color' => '#3FAE7A', 'is_food' => true]),
            $this->e('product.created', ['product_id' => $product, 'category_id' => $cat, 'name' => 'Coca 33cl', 'sale_price' => 400, 'unit' => 'piece', 'barcode' => '5449000000996', 'initial_stock' => $initialStock, 'alert_threshold' => '5.000']),
            $this->e('cash_session.opened', ['session_id' => $session, 'opening_float' => 5000], $session),
        ];
        if (!$withSale) {
            return [$events, $product, $session];
        }
        $events[] = $this->e('sale.validated', [
                'sale_id' => Ids::new(), 'ticket_no' => 'C01-000001', 'customer_id' => $this->customerId,
                'subtotal' => 800, 'discount_total' => 0, 'total' => 800, 'change_given' => 200,
                'lines' => [['product_id' => $product, 'name' => 'Coca 33cl', 'unit_price' => 400, 'qty' => $qty, 'line_total' => 800 * (int) $qty / 2]],
                'payments' => [['method' => 'cash', 'amount' => 800]],
            ], $session);

        return [$events, $product, $session];
    }

    public function testDayOfTradeIsAppliedAndProjected(): void
    {
        [$events, $product, $session] = $this->dayOfTrade();
        $r = $this->push($this->token, $this->deviceId, $events);
        self::assertSame(200, $this->status(), json_encode($r));
        self::assertSame(['applied'], array_values(array_unique(self::statuses($r))), json_encode($r));
        self::assertSame('8.000', $this->db->fetchOne('SELECT stock_qty FROM products WHERE id = ?', [$product]));
        self::assertSame(2, (int) $this->db->fetchOne('SELECT COUNT(*) FROM stock_movements WHERE product_id = ?', [$product]));

        // Clôture juste : 5 000 + 800.
        $close = $this->e('cash_session.closed', ['session_id' => $session, 'counted' => 5800, 'theoretical' => 5800, 'gap' => 0, 'gap_confirmed' => false], $session);
        $r = $this->push($this->token, $this->deviceId, [$close]);
        self::assertSame('applied', self::statuses($r)[$close['event_id']]);
        self::assertSame('closed', $this->db->fetchOne('SELECT status FROM cash_sessions WHERE id = ?', [$session]));

        // Journal d'audit chaîné et intact.
        $audit = (new \App\Sync\AuditWriter($this->db))->verify($this->shopId);
        self::assertTrue($audit['valid'], json_encode($audit));
    }

    public function testReplayedBatchIsAcknowledgedAsDuplicateWithoutEffect(): void
    {
        [$events, $product] = $this->dayOfTrade();
        $this->push($this->token, $this->deviceId, $events);
        $r = $this->push($this->token, $this->deviceId, $events);
        self::assertSame(200, $this->status());
        self::assertSame(['duplicate'], array_values(array_unique(self::statuses($r))));
        self::assertSame('8.000', $this->db->fetchOne('SELECT stock_qty FROM products WHERE id = ?', [$product]));
        self::assertSame(1, (int) $this->db->fetchOne('SELECT COUNT(*) FROM sales'));
    }

    public function testBatchOrderDoesNotMatter(): void
    {
        [$events] = $this->dayOfTrade();
        $r = $this->push($this->token, $this->deviceId, array_reverse($events));
        self::assertSame(200, $this->status(), json_encode($r));
        self::assertCount(4, array_filter(self::statuses($r), fn ($s) => 'applied' === $s));
    }

    public function testSequenceGapSuspendsThePhone(): void
    {
        [$events] = $this->dayOfTrade();
        unset($events[1]);
        $r = $this->push($this->token, $this->deviceId, array_values($events));
        self::assertSame(409, $this->status());
        self::assertSame('sequence_gap', $r['code']);
        self::assertSame('suspended', $this->db->fetchOne('SELECT status FROM devices WHERE id = ?', [$this->deviceId]));
        self::assertSame(0, (int) $this->db->fetchOne('SELECT COUNT(*) FROM events'));
        self::assertSame('device_suspended', $this->db->fetchOne('SELECT type FROM alerts'));
        $this->push($this->token, $this->deviceId, []);
        self::assertSame(403, $this->status());
    }

    public function testTamperedEventBreaksTheChain(): void
    {
        [$events] = $this->dayOfTrade();
        $events[3]['payload']['total'] = 100;
        $r = $this->push($this->token, $this->deviceId, $events);
        self::assertSame(409, $this->status());
        self::assertSame('hash_mismatch', $r['code']);
    }

    public function testOversellIsFlaggedNotRefused(): void
    {
        [$events, $product] = $this->dayOfTrade('1.000', '2.000');
        $r = $this->push($this->token, $this->deviceId, $events);
        self::assertSame('flagged', self::statuses($r)[$events[3]['event_id']]);
        self::assertSame('-1.000', $this->db->fetchOne('SELECT stock_qty FROM products WHERE id = ?', [$product]));
        self::assertSame('Produit Coca 33cl en rupture de stock observée, 1 unité vendue hors stock (Awa Ndzana). À régulariser.',
            $this->db->fetchOne("SELECT message FROM alerts WHERE type = 'oversell'"));
        self::assertGreaterThan(0, (int) $this->db->fetchOne("SELECT COUNT(*) FROM outgoing_mails WHERE template = 'alert'"), 'e-mail au gérant');

        // Une seconde survente ne double pas l'alerte ; la réception qui ramène le stock à 0 la clôt.
        $session = $events[2]['payload']['session_id'];
        $r = $this->push($this->token, $this->deviceId, [$this->e('sale.validated', [
            'sale_id' => Ids::new(), 'ticket_no' => 'C01-000002', 'subtotal' => 400, 'total' => 400,
            'lines' => [['product_id' => $product, 'unit_price' => 400, 'qty' => '1.000', 'line_total' => 400]],
            'payments' => [['method' => 'cash', 'amount' => 400]],
        ], $session)]);
        self::assertSame('applied', $r['acks'][0]['status']);
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM alerts WHERE type = 'oversell'"));
        $this->push($this->token, $this->deviceId, [$this->e('stock.adjusted', ['movement_id' => Ids::new(), 'product_id' => $product, 'type' => 'in', 'qty' => '1.000', 'reason' => 'Réception fournisseur'])]);
        self::assertSame('open', $this->db->fetchOne("SELECT status FROM alerts WHERE type = 'oversell'"), 'stock encore à −1');
        $this->push($this->token, $this->deviceId, [$this->e('stock.adjusted', ['movement_id' => Ids::new(), 'product_id' => $product, 'type' => 'in', 'qty' => '1.000', 'reason' => 'Réception fournisseur'])]);
        self::assertSame('closed', $this->db->fetchOne("SELECT status FROM alerts WHERE type = 'oversell'"));
        self::assertStringContainsString('"status":"closed"', json_encode($this->json('GET', '/api/v1/sync/pull?cursor=0&limit=500', [], $this->token)));
    }

    public function testManagerClosesAnAlert(): void
    {
        [$events] = $this->dayOfTrade('1.000', '2.000');
        $this->push($this->token, $this->deviceId, $events);
        $alert = $this->db->fetchOne("SELECT id FROM alerts WHERE type = 'oversell'");
        $r = $this->push($this->token, $this->deviceId, [
            $this->e('alert.closed', ['alert_id' => $alert]),
            $this->e('alert.closed', ['alert_id' => Ids::new()]),
        ]);
        self::assertSame(['applied', 'rejected'], array_column($r['acks'], 'status'));
        self::assertSame('closed', $this->db->fetchOne('SELECT status FROM alerts WHERE id = ?', [$alert]));
    }

    public function testTicketGapRaisesAlert(): void
    {
        [$events] = $this->dayOfTrade(withSale: false);
        $product = $events[1]['payload']['product_id'];
        $session = $events[2]['payload']['session_id'];
        $events[] = $this->e('sale.validated', [
            'sale_id' => Ids::new(), 'ticket_no' => 'C01-000003', 'subtotal' => 400, 'total' => 400,
            'lines' => [['product_id' => $product, 'unit_price' => 400, 'qty' => '1.000', 'line_total' => 400]],
            'payments' => [['method' => 'cash', 'amount' => 400]],
        ], $session);
        $r = $this->push($this->token, $this->deviceId, $events);
        self::assertSame('flagged', self::statuses($r)[$events[3]['event_id']]);
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM alerts WHERE type = 'ticket_gap'"));
    }

    public function testInconsistentSaleIsRejectedAndKeptInJournal(): void
    {
        [$events] = $this->dayOfTrade(withSale: false);
        $events[] = $this->e('sale.validated', [
            'sale_id' => Ids::new(), 'ticket_no' => 'C01-000001', 'subtotal' => 400, 'total' => 300,
            'lines' => [['product_id' => $events[1]['payload']['product_id'], 'unit_price' => 400, 'qty' => '1.000', 'line_total' => 400]],
            'payments' => [['method' => 'cash', 'amount' => 300]],
        ], $events[2]['payload']['session_id']);
        $r = $this->push($this->token, $this->deviceId, $events);
        self::assertSame('rejected', self::statuses($r)[$events[3]['event_id']]);
        self::assertSame('rejected', $this->db->fetchOne('SELECT status FROM events WHERE event_id = ?', [$events[3]['event_id']]));
        self::assertSame(0, (int) $this->db->fetchOne('SELECT COUNT(*) FROM sales'));
    }

    public function testCashierCannotEditCatalogue(): void
    {
        $cashier = Ids::new();
        $this->db->insert('users', ['id' => $cashier, 'msisdn' => '+237650000003', 'name' => 'Paul', 'status' => 'active', 'locale' => 'fr', 'created_at' => '2026-12-10T00:00:00.000Z']);
        $this->db->insert('memberships', ['id' => Ids::new(), 'user_id' => $cashier, 'shop_id' => $this->shopId, 'role' => 'cashier', 'status' => 'active', 'can_cancel_sales' => 0, 'created_at' => '2026-12-10T00:00:00.000Z']);
        $e = $this->event($this->deviceId, $this->shopId, $cashier, 'product.created', ['product_id' => Ids::new(), 'name' => 'Pain', 'sale_price' => 150]);
        $r = $this->push($this->token, $this->deviceId, [$e]);
        self::assertSame('rejected', self::statuses($r)[$e['event_id']]);
        self::assertSame(0, (int) $this->db->fetchOne('SELECT COUNT(*) FROM products'));
    }

    public function testPullReturnsShopChangesFromCursor(): void
    {
        [$events, $product] = $this->dayOfTrade();
        $this->push($this->token, $this->deviceId, $events);
        $page = $this->json('GET', '/api/v1/sync/pull?cursor=0&limit=3', [], $this->token);
        self::assertSame(200, $this->status());
        self::assertCount(3, $page['changes']);
        self::assertTrue($page['has_more']);
        $all = $this->json('GET', '/api/v1/sync/pull?cursor='.$page['next_cursor'].'&limit=1000', [], $this->token);
        self::assertFalse($all['has_more']);
        $entities = array_column(array_merge($page['changes'], $all['changes']), 'entity');
        self::assertContains('product', $entities);
        self::assertContains('cash_session', $entities);
        $last = array_values(array_filter($all['changes'], fn ($c) => 'product' === $c['entity'] && $c['id'] === $product));
        self::assertSame('8.000', end($last)['data']['stock_qty']);
    }

    public function testShopsAreIsolated(): void
    {
        [$events] = $this->dayOfTrade();
        $this->push($this->token, $this->deviceId, $events);
        [$tokenB, $userB, $deviceB, $shopB] = $this->owner('bea@example.cm', '+237699999999');

        $page = $this->json('GET', '/api/v1/sync/pull?cursor=0', [], $tokenB);
        foreach ($page['changes'] as $c) {
            self::assertNotSame('Coca 33cl', $c['data']['name'] ?? null);
        }
        // Réutiliser l'identifiant d'un produit de A dans B est refusé.
        $steal = $this->event($deviceB, $shopB, $userB, 'product.updated', ['product_id' => $events[1]['payload']['product_id'], 'name' => 'Volé']);
        $r = $this->push($tokenB, $deviceB, [$steal]);
        self::assertSame('rejected', self::statuses($r)[$steal['event_id']] ?? json_encode($r));
        self::assertSame('Coca 33cl', $this->db->fetchOne('SELECT name FROM products WHERE id = ?', [$events[1]['payload']['product_id']]));
        // Un événement qui vise le commerce A depuis le téléphone B est refusé.
        $foreign = $this->event($deviceB, $this->shopId, $userB, 'category.upserted', ['category_id' => Ids::new(), 'name' => 'Intrus', 'color' => '#000000']);
        $this->push($tokenB, $deviceB, [$foreign]);
        self::assertSame(422, $this->status());
        self::assertSame(0, (int) $this->db->fetchOne("SELECT COUNT(*) FROM categories WHERE name = 'Intrus'"));
    }
}
