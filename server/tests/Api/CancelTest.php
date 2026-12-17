<?php

namespace App\Tests\Api;

use App\Support\Ids;
use App\Tests\KoloTestCase;

/** Remises et annulation de vente (US9, FR-026 à FR-028). */
final class CancelTest extends KoloTestCase
{
    private string $token;
    private string $owner;
    private string $device;
    private string $shop;
    private string $product;
    private int $ticket = 0;

    protected function setUp(): void
    {
        parent::setUp();
        [$this->token, $this->owner, $this->device, $this->shop] = $this->owner();
        $this->product = Ids::new();
        $cat = Ids::new();
        $this->send('category.upserted', ['category_id' => $cat, 'name' => 'Boissons', 'color' => '#3FAE7A', 'is_food' => true]);
        $this->send('product.created', ['product_id' => $this->product, 'category_id' => $cat, 'name' => 'Coca 33cl', 'sale_price' => 400, 'unit' => 'piece', 'initial_stock' => '50.000', 'alert_threshold' => '5.000']);
    }

    private function send(string $type, array $payload, ?string $session = null, ?string $user = null): array
    {
        $r = $this->push($this->token, $this->device, [$this->event($this->device, $this->shop, $user ?? $this->owner, $type, $payload, $session)]);
        self::assertSame(200, $this->status(), json_encode($r));

        return $r['acks'][0];
    }

    private function open(?string $user = null): string
    {
        $id = Ids::new();
        $this->send('cash_session.opened', ['session_id' => $id, 'opening_float' => 5000], $id, $user);

        return $id;
    }

    private function sell(string $session, ?string $user = null, int $discount = 0, array $over = []): string
    {
        $id = Ids::new();
        $ack = $this->send('sale.validated', $over + [
            'sale_id' => $id, 'ticket_no' => sprintf('C01-%06d', ++$this->ticket),
            'subtotal' => 800, 'discount_total' => $discount, 'total' => 800 - $discount,
            'lines' => [['product_id' => $this->product, 'unit_price' => 400, 'qty' => '2.000', 'line_total' => 800]],
            'payments' => [['method' => 'cash', 'amount' => 800 - $discount]],
        ], $session, $user);
        self::assertSame('applied', $ack['status'], json_encode([$ack, $this->db->fetchFirstColumn('SELECT message FROM alerts')], JSON_UNESCAPED_UNICODE));

        return $id;
    }

    private function cancel(string $sale, string $session, ?string $user = null, ?string $by = null): array
    {
        return $this->send('sale.cancelled', [
            'sale_id' => $sale, 'reverse_sale_id' => Ids::new(), 'reason' => 'Erreur de saisie',
            'authorized_by' => $by ?? $this->owner, 'session_id' => $session,
        ], $session, $user);
    }

    private function cashier(bool $canCancel = false): string
    {
        $u = Ids::new();
        $ack = $this->send('membership.created', ['membership_id' => Ids::new(), 'user_id' => $u, 'user_name' => 'Bob', 'user_msisdn' => '+237670000002', 'role' => 'cashier', 'can_cancel_sales' => $canCancel]);
        self::assertSame('applied', $ack['status']);

        return $u;
    }

    private function stock(): string
    {
        return $this->db->fetchOne('SELECT stock_qty FROM products WHERE id = ?', [$this->product]);
    }

    public function testCancelRestoresStockAndCashAndKeepsTheTicket(): void
    {
        $session = $this->open();
        $sale = $this->sell($session, null, 100);
        self::assertSame('48.000', $this->stock());
        self::assertContains($this->cancel($sale, $session)['status'], ['applied', 'flagged']);

        self::assertSame('50.000', $this->stock());
        $s = $this->db->fetchAssociative('SELECT * FROM sales WHERE id = ?', [$sale]);
        self::assertSame(['cancelled', 'C01-000001', 700, 'Erreur de saisie'], [$s['status'], $s['ticket_no'], (int) $s['total'], $s['cancel_reason']]);
        $r = $this->db->fetchAssociative('SELECT * FROM sales WHERE cancels_sale_id = ?', [$sale]);
        self::assertSame(['A-C01-000001', -700, $this->owner], [$r['ticket_no'], (int) $r['total'], $r['cancelled_by']]);
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM audit_entries WHERE action = 'sale.cancelled'"));

        self::assertSame('rejected', $this->cancel($sale, $session)['status'], 'une seule annulation');

        // La numérotation continue sans trou et la caisse retombe sur le fond + la seconde vente.
        $this->sell($session);
        $ack = $this->send('cash_session.closed', ['session_id' => $session, 'counted' => 5800, 'theoretical' => 5800, 'gap' => 0], $session);
        self::assertSame('applied', $ack['status']);
    }

    public function testClosedSessionIsNotTouched(): void
    {
        $first = $this->open();
        $sale = $this->sell($first);
        $this->send('cash_session.closed', ['session_id' => $first, 'counted' => 5800, 'theoretical' => 5800, 'gap' => 0], $first);
        self::assertSame('rejected', $this->cancel($sale, $first)['status']);

        $second = $this->open();
        $this->cancel($sale, $second);
        self::assertSame(5800, (int) $this->db->fetchOne('SELECT theoretical FROM cash_sessions WHERE id = ?', [$first]));
        self::assertSame($second, $this->db->fetchOne('SELECT session_id FROM sales WHERE cancels_sale_id = ?', [$sale]));
        $ack = $this->send('cash_session.closed', ['session_id' => $second, 'counted' => 4200, 'theoretical' => 4200, 'gap' => 0], $second);
        self::assertSame('applied', $ack['status'], 'les 800 F rendus sortent de la caisse du jour');
    }

    public function testCashierNeedsTheRightOrAManager(): void
    {
        $bob = $this->cashier();
        $session = $this->open($bob);
        $sale = $this->sell($session, $bob);
        self::assertSame('rejected', $this->cancel($sale, $session, $bob, $bob)['status']);
        self::assertSame('48.000', $this->stock());
        self::assertNotSame('rejected', $this->cancel($sale, $session, $bob, $this->owner)['status']);
    }

    public function testCashierWithTheRightCancelsAlone(): void
    {
        $bob = $this->cashier(true);
        $session = $this->open($bob);
        $sale = $this->sell($session, $bob);
        self::assertNotSame('rejected', $this->cancel($sale, $session, $bob, $bob)['status']);
    }

    public function testRatioAboveTenPercentAlertsOnce(): void
    {
        $session = $this->open();
        $sales = [];
        for ($i = 0; $i < 10; ++$i) {
            $sales[] = $this->sell($session);
        }
        self::assertSame('applied', $this->cancel($sales[0], $session)['status'], '1 sur 10 : pas d\'alerte');
        self::assertSame('flagged', $this->cancel($sales[1], $session)['status'], '2 sur 10');
        self::assertSame('applied', $this->cancel($sales[2], $session)['status'], 'déjà signalé aujourd\'hui');
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM alerts WHERE type = 'cancel_ratio'"));
    }

    public function testCreditIsTakenBackFromTheCustomer(): void
    {
        $session = $this->open();
        $c = Ids::new();
        $this->send('customer.upserted', ['customer_id' => $c, 'name' => 'Maman Rose']);
        $this->db->update('customers', ['credit_limit' => 5000], ['id' => $c]);
        $sale = $this->sell($session, null, 0, ['customer_id' => $c, 'payments' => [['method' => 'credit', 'amount' => 800]]]);
        self::assertSame(800, (int) $this->db->fetchOne('SELECT balance FROM customers WHERE id = ?', [$c]));
        $this->cancel($sale, $session);
        self::assertSame(0, (int) $this->db->fetchOne('SELECT balance FROM customers WHERE id = ?', [$c]));
    }

    public function testDiscountListIsKeptByManagers(): void
    {
        $id = Ids::new();
        self::assertSame('applied', $this->send('discount.upserted', ['discount_id' => $id, 'label' => 'Habitué', 'amount' => 500])['status']);
        self::assertSame('rejected', $this->send('discount.upserted', ['discount_id' => Ids::new(), 'label' => 'Rien', 'amount' => 0])['status']);
        $bob = $this->cashier();
        self::assertSame('rejected', $this->send('discount.upserted', ['discount_id' => $id, 'label' => 'Habitué', 'amount' => 5000], null, $bob)['status']);
        self::assertSame('applied', $this->send('discount.upserted', ['discount_id' => $id, 'label' => 'Habitué', 'amount' => 500, 'active' => false])['status']);
        self::assertSame(0, (int) $this->db->fetchOne('SELECT active FROM discounts WHERE id = ?', [$id]));

        // Une remise plus grande que le panier rend la vente incohérente : refusée.
        $session = $this->open();
        $ack = $this->send('sale.validated', [
            'sale_id' => Ids::new(), 'ticket_no' => 'C01-000001', 'subtotal' => 400, 'discount_total' => 500, 'total' => 0,
            'lines' => [['product_id' => $this->product, 'unit_price' => 400, 'qty' => '1.000', 'line_total' => 400]],
            'payments' => [['method' => 'cash', 'amount' => 0]],
        ], $session);
        self::assertSame('rejected', $ack['status']);
    }
}
