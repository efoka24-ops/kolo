<?php

namespace App\Tests\Api;

use App\Support\Ids;
use App\Tests\KoloTestCase;

/** Spec 002, FR-009 / S019 : ventes après l'échéance d'un commerce impayé gardées et signalées. */
final class SaleAfterDueTest extends KoloTestCase
{
    public function testSalesAfterTheDueDateAreKeptAndFlaggedOncePerDay(): void
    {
        [$token, $owner, $device, $shop] = $this->owner();
        $this->db->update('shops', ['access_until' => '2026-01-01', 'blocked_after' => '2026-01-31'], ['id' => $shop]);
        $product = Ids::new();
        $session = Ids::new();
        $sale = fn (int $n) => $this->event($device, $shop, $owner, 'sale.validated', [
            'sale_id' => Ids::new(), 'ticket_no' => sprintf('C01-%06d', $n), 'subtotal' => 1000, 'total' => 1000,
            'lines' => [['product_id' => $product, 'unit_price' => 1000, 'qty' => '1.000', 'line_total' => 1000]],
            'payments' => [['payment_id' => Ids::new(), 'method' => 'cash', 'amount' => 1000]],
        ], $session);
        $r = $this->push($token, $device, [
            $this->event($device, $shop, $owner, 'product.created', ['product_id' => $product, 'name' => 'Riz', 'sale_price' => 1000, 'unit' => 'piece', 'initial_stock' => '10.000', 'alert_threshold' => '1.000']),
            $this->event($device, $shop, $owner, 'cash_session.opened', ['session_id' => $session, 'opening_float' => 0], $session),
            $sale(1),
            $sale(2),
        ]);
        self::assertSame(2, (int) $this->db->fetchOne('SELECT COUNT(*) FROM sales WHERE shop_id = ?', [$shop]), json_encode($r));
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM alerts WHERE type = 'sale_after_due'"));
        self::assertStringContainsString('après l’échéance (accès jusqu’au 31/01/2026', (string) $this->db->fetchOne("SELECT message FROM alerts WHERE type = 'sale_after_due'"));

        // Commerce en règle : rien n'est signalé.
        $this->db->update('shops', ['access_until' => '2099-01-01', 'blocked_after' => '2099-01-31'], ['id' => $shop]);
        $this->db->executeStatement("DELETE FROM alerts WHERE type = 'sale_after_due'");
        $this->push($token, $device, [$sale(3)]);
        self::assertSame(0, (int) $this->db->fetchOne("SELECT COUNT(*) FROM alerts WHERE type = 'sale_after_due'"));
    }
}
