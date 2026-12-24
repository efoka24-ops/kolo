<?php

namespace App\Tests\Api;

use App\Support\Ids;
use App\Tests\KoloTestCase;

/** Clients, crédit et fidélité (US13 à US15, FR-038 à FR-043). */
final class CustomerCreditTest extends KoloTestCase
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
        $this->send('product.created', ['product_id' => $this->product, 'name' => 'Riz', 'sale_price' => 1000, 'unit' => 'piece', 'initial_stock' => '500.000', 'alert_threshold' => '5.000']);
    }

    private function send(string $type, array $payload, ?string $session = null, ?string $user = null): array
    {
        $r = $this->push($this->token, $this->device, [$this->event($this->device, $this->shop, $user ?? $this->owner, $type, $payload, $session)]);
        self::assertSame(200, $this->status(), json_encode($r));

        return $r['acks'][0];
    }

    private function customer(string $name = 'Awa'): string
    {
        $id = Ids::new();
        self::assertSame('applied', $this->send('customer.upserted', ['customer_id' => $id, 'name' => $name, 'msisdn' => '+237690000099'])['status']);

        return $id;
    }

    private function sale(string $session, ?string $customer, int $total, string $method = 'cash', int $discount = 0): array
    {
        $id = Ids::new();
        $qty = intdiv($total + $discount, 1000);

        return ['id' => $id, 'ack' => $this->send('sale.validated', [
            'sale_id' => $id, 'ticket_no' => sprintf('C01-%06d', ++$this->ticket), 'customer_id' => $customer,
            'subtotal' => $qty * 1000, 'discount_total' => $discount, 'total' => $total,
            'lines' => [['product_id' => $this->product, 'unit_price' => 1000, 'qty' => sprintf('%d.000', $qty), 'line_total' => $qty * 1000]],
            'payments' => [['method' => $method, 'amount' => $total]],
        ], $session)];
    }

    private function row(string $id): array
    {
        return $this->db->fetchAssociative('SELECT credit_limit, balance, points FROM customers WHERE id = ?', [$id]);
    }

    private function alerts(string $type): array
    {
        return $this->db->fetchFirstColumn('SELECT message FROM alerts WHERE type = ?', [$type]);
    }

    public function testCreditLimitIsTracedAndReservedToManagers(): void
    {
        $awa = $this->customer();
        self::assertSame('applied', $this->send('customer.credit_limit_set', ['customer_id' => $awa, 'limit' => 50000])['status']);
        self::assertSame('applied', $this->send('customer.credit_limit_set', ['customer_id' => $awa, 'limit' => 40000])['status']);
        self::assertSame(40000, (int) $this->row($awa)['credit_limit']);
        self::assertSame(
            [['old_limit' => 0, 'new_limit' => 50000], ['old_limit' => 50000, 'new_limit' => 40000]],
            array_map(fn ($r) => array_map('intval', $r), $this->db->fetchAllAssociative('SELECT old_limit, new_limit FROM customer_limit_changes WHERE customer_id = ? ORDER BY old_limit', [$awa]))
        );
        self::assertSame($this->owner, $this->db->fetchOne('SELECT user_id FROM customer_limit_changes LIMIT 1'));

        $default = $this->db->fetchOne('SELECT id FROM customers WHERE shop_id = ? AND is_default = ?', [$this->shop, true], [1 => 'string', 2 => 'boolean']);
        $ack = $this->send('customer.credit_limit_set', ['customer_id' => $default, 'limit' => 1000]);
        self::assertSame(['rejected', 'Le client divers n’a pas de crédit.'], [$ack['status'], $ack['reason'] ?? $ack['message'] ?? null]);

        $cashier = Ids::new();
        $this->send('membership.created', ['membership_id' => Ids::new(), 'user_id' => $cashier, 'user_name' => 'Bob', 'user_msisdn' => '+237670000002', 'role' => 'cashier', 'can_cancel_sales' => false]);
        self::assertSame('rejected', $this->send('customer.credit_limit_set', ['customer_id' => $awa, 'limit' => 999999], null, $cashier)['status']);
        self::assertSame(40000, (int) $this->row($awa)['credit_limit']);
    }

    public function testRepaymentInCashEntersTheTillAndOverpaymentRaisesAnAlert(): void
    {
        $awa = $this->customer();
        $this->send('customer.credit_limit_set', ['customer_id' => $awa, 'limit' => 50000]);
        $session = Ids::new();
        $this->send('cash_session.opened', ['session_id' => $session, 'opening_float' => 5000], $session);
        self::assertSame('applied', $this->sale($session, $awa, 45000, 'credit')['ack']['status']);
        self::assertSame(45000, (int) $this->row($awa)['balance']);

        $ack = $this->send('credit.repaid', ['repayment_id' => Ids::new(), 'customer_id' => $awa, 'method' => 'cash', 'amount' => 20000, 'session_id' => $session], $session);
        self::assertSame('applied', $ack['status']);
        self::assertSame(25000, (int) $this->row($awa)['balance']);
        self::assertSame('20000', (string) $this->db->fetchOne("SELECT amount FROM cash_movements WHERE session_id = ? AND reason = 'remboursement_credit'", [$session]));

        // Clôture : fond 5 000 + remboursement 20 000 ; la vente à crédit n'apporte pas d'espèces.
        $this->send('cash_session.closed', ['session_id' => $session, 'counted' => 25000, 'theoretical' => 25000, 'gap' => 0], $session);
        self::assertSame(['theoretical' => 25000, 'gap' => 0], array_map('intval', $this->db->fetchAssociative('SELECT theoretical, gap FROM cash_sessions WHERE id = ?', [$session])));
        self::assertSame([], $this->alerts('session_divergence'));

        // Deux téléphones hors ligne encaissent le même encours : l'argent est gardé, une alerte prévient.
        $s2 = Ids::new();
        $this->send('cash_session.opened', ['session_id' => $s2, 'opening_float' => 0], $s2);
        $this->send('credit.repaid', ['repayment_id' => Ids::new(), 'customer_id' => $awa, 'method' => 'cash', 'amount' => 25000, 'session_id' => $s2], $s2);
        self::assertSame('flagged', $this->send('credit.repaid', ['repayment_id' => Ids::new(), 'customer_id' => $awa, 'method' => 'cash', 'amount' => 5000, 'session_id' => $s2], $s2)['status']);
        self::assertSame(-5000, (int) $this->row($awa)['balance']);
        self::assertSame(['Remboursement de « Awa » au-delà de son encours : 5 000 F trop perçus (deux téléphones ?). À rendre ou à garder en avoir.'], $this->alerts('credit_overpaid'));
    }

    public function testLoyaltyEarnRedeemReverseAndDefaultCustomer(): void
    {
        $awa = $this->customer();
        $session = Ids::new();
        $this->send('cash_session.opened', ['session_id' => $session, 'opening_float' => 0], $session);

        $sale = $this->sale($session, $awa, 4000);
        self::assertSame(40, (int) $this->row($awa)['points'], 'vente de 4 000 : +40 points');
        $default = $this->db->fetchOne('SELECT id FROM customers WHERE shop_id = ? AND is_default = ?', [$this->shop, true], [1 => 'string', 2 => 'boolean']);
        $this->sale($session, $default, 3000);
        self::assertSame(0, (int) $this->row($default)['points'], 'aucun point pour le client divers');

        $this->sale($session, $awa, 7000); // 110 points
        $next = Ids::new();
        self::assertSame('applied', $this->send('loyalty.redeemed', ['redemption_id' => Ids::new(), 'customer_id' => $awa, 'points' => 100, 'sale_id' => $next])['status']);
        self::assertSame(10, (int) $this->row($awa)['points']);
        // La vente qui porte la remise de 500 : 1 500 payés → +15 points.
        $this->sale($session, $awa, 1500, 'cash', 500);
        self::assertSame(25, (int) $this->row($awa)['points']);

        // Annuler la première vente retire ses 40 points (le solde peut passer en négatif).
        $this->send('sale.cancelled', ['sale_id' => $sale['id'], 'reverse_sale_id' => Ids::new(), 'reason' => 'Erreur', 'authorized_by' => $this->owner, 'session_id' => $session], $session);
        self::assertSame(-15, (int) $this->row($awa)['points']);

        // Barème du commerce : 1 point pour 200 F.
        self::assertSame('applied', $this->send('loyalty_settings.updated', ['fcfa_per_point' => 200, 'redeem_points' => 50, 'redeem_value' => 250])['status']);
        $this->sale($session, $awa, 2000);
        self::assertSame(-5, (int) $this->row($awa)['points']);

        self::assertSame('flagged', $this->send('loyalty.redeemed', ['redemption_id' => Ids::new(), 'customer_id' => $awa, 'points' => 50])['status']);
        self::assertCount(1, $this->alerts('loyalty_negative'));
    }
}
