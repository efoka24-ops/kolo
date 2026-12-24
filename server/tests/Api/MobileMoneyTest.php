<?php

namespace App\Tests\Api;

use App\Controller\Api\OperatorCallbackController;
use App\Integrations\MobileMoney\FakeGateway;
use App\Integrations\MobileMoney\GatewayResult;
use App\Integrations\MobileMoney\SungkuGateway;
use App\Support\Clock;
use App\Support\Ids;
use App\Tests\KoloTestCase;
use Symfony\Component\HttpClient\MockHttpClient;
use Symfony\Component\HttpClient\Response\MockResponse;

/** Paiement TRU GROUP Money par USSD push (US16, FR-029) : passerelle factice, aucun appel réel. */
final class MobileMoneyTest extends KoloTestCase
{
    private const SECRET = 'secret-de-test-sans-valeur';

    private string $token;
    private string $owner;
    private string $device;
    private string $shop;
    private FakeGateway $gateway;

    protected function setUp(): void
    {
        parent::setUp();
        [$this->token, $this->owner, $this->device, $this->shop] = $this->owner();
        $this->gateway = static::getContainer()->get(FakeGateway::class);
    }

    private function pay(string $msisdn = '+237670000099', int $amount = 3000, ?string $id = null): array
    {
        return $this->json('POST', '/api/v1/payments/mobile-money', [
            'payment_id' => $id ?? Ids::new(), 'sale_id' => Ids::new(), 'msisdn' => $msisdn, 'amount' => $amount,
        ], $this->token);
    }

    private function webhook(array $body, ?int $ts = null, ?string $secret = null): array
    {
        $raw = json_encode($body);
        $ts = (string) ($ts ?? time());
        $sig = 'sha256='.hash_hmac('sha256', $ts.'.'.$raw, $secret ?? self::SECRET);
        $this->client->request('POST', '/api/v1/webhooks/sungku', [], [], [
            'CONTENT_TYPE' => 'application/json', 'HTTP_X_APISUNGKU_TIMESTAMP' => $ts, 'HTTP_X_APISUNGKU_SIGNATURE' => $sig,
        ], $raw);

        return json_decode((string) $this->client->getResponse()->getContent(), true) ?? [];
    }

    public function testPaymentConfirmedByStatusThenSaleKeepsTheOperatorReference(): void
    {
        $id = Ids::new();
        $r = $this->pay(id: $id);
        self::assertSame(202, $this->status());
        self::assertSame(['payment_id' => $id, 'status' => 'pending'], array_intersect_key($r, ['payment_id' => 1, 'status' => 1]));
        self::assertSame([[$id, '+237670000099', 3000]], $this->gateway->requests);

        // Relancer la même demande ne renvoie pas un second USSD push.
        $this->pay(id: $id);
        self::assertCount(1, $this->gateway->requests);

        $this->gateway->states['tx-'.$id] = GatewayResult::CONFIRMED;
        $s = $this->json('GET', '/api/v1/payments/'.$id, [], $this->token);
        self::assertSame(['confirmed', 'OP-'.substr($id, -6)], [$s['status'], $s['operator_ref']]);

        // Le téléphone valide la vente : le statut et la référence viennent du serveur.
        $session = Ids::new();
        $product = Ids::new();
        $this->push($this->token, $this->device, [
            $this->event($this->device, $this->shop, $this->owner, 'product.created', ['product_id' => $product, 'name' => 'Riz', 'sale_price' => 3000, 'unit' => 'piece', 'initial_stock' => '10.000', 'alert_threshold' => '1.000']),
            $this->event($this->device, $this->shop, $this->owner, 'cash_session.opened', ['session_id' => $session, 'opening_float' => 0], $session),
            $this->event($this->device, $this->shop, $this->owner, 'sale.validated', [
                'sale_id' => Ids::new(), 'ticket_no' => 'C01-000001', 'subtotal' => 3000, 'total' => 3000,
                'lines' => [['product_id' => $product, 'unit_price' => 3000, 'qty' => '1.000', 'line_total' => 3000]],
                'payments' => [['payment_id' => $id, 'method' => 'mobile_money', 'amount' => 3000, 'status' => 'confirmed']],
            ], $session),
        ]);
        self::assertSame(['confirmed', 'OP-'.substr($id, -6)], array_values($this->db->fetchAssociative("SELECT status, operator_ref FROM payments WHERE method = 'mobile_money'")));

        // Annulation (FR-031) : la passerelle ne rembourse pas encore, le gérant est prévenu de rembourser.
        $sale = (string) $this->db->fetchOne('SELECT sale_id FROM payments WHERE id = ?', [$id]);
        $ack = $this->push($this->token, $this->device, [$this->event($this->device, $this->shop, $this->owner, 'sale.cancelled', [
            'sale_id' => $sale, 'reverse_sale_id' => Ids::new(), 'reason' => 'Erreur', 'authorized_by' => $this->owner, 'session_id' => $session,
        ], $session)]);
        self::assertContains(array_values(self::statuses($ack))[0] ?? null, ['applied', 'flagged']);
        self::assertSame('refund_due', $this->db->fetchOne('SELECT status FROM mobile_money_payments WHERE id = ?', [$id]));
        self::assertStringContainsString('C01-000001 annulée : 3 000 F payés en TRU GROUP Money', (string) $this->db->fetchOne("SELECT message FROM alerts WHERE type = 'mobile_money_refund'"));
        self::assertSame('pending', $this->db->fetchOne("SELECT status FROM payments WHERE method = 'mobile_money' AND amount < 0"));
        // Clôture : la part mobile money n'entre pas dans le théorique espèces.
        $this->push($this->token, $this->device, [$this->event($this->device, $this->shop, $this->owner, 'cash_session.closed', ['session_id' => $session, 'counted' => 0, 'theoretical' => 0, 'gap' => 0], $session)]);
        self::assertSame(0, (int) $this->db->fetchOne('SELECT theoretical FROM cash_sessions WHERE id = ?', [$session]));

        // La synchro annonce la fonction ouverte et redescend le paiement, sans le numéro du client.
        $pull = $this->json('GET', '/api/v1/sync/pull?cursor=0', [], $this->token);
        self::assertTrue($pull['features']['mobile_money']);
        $change = array_values(array_filter($pull['changes'], fn ($c) => 'payment' === $c['entity']));
        self::assertSame(['confirmed', 'refund_due'], array_slice(array_map(fn ($c) => $c['data']['status'], $change), -2));
        self::assertStringNotContainsString('670000099', json_encode($pull));
    }

    public function testRefusedUnknownAndMalformedNumbers(): void
    {
        $r = $this->pay('+237670000001');
        self::assertSame(['failed', 'Numéro sans compte mobile money.'], [$r['status'], $r['message']]);

        // Pas de réponse de la passerelle : on reste en attente, jamais d'échec supposé.
        $r = $this->pay('+237670000002');
        self::assertSame('pending', $r['status']);

        $this->pay('12345');
        self::assertSame(422, $this->status());
        self::assertCount(2, $this->gateway->requests, 'un numéro mal formé n’est jamais envoyé');
    }

    public function testExpiryThenLateConfirmationIsKeptAndSignalled(): void
    {
        $id = Ids::new();
        $this->pay(id: $id);
        $this->db->update('mobile_money_payments', ['created_at' => Clock::inSeconds(-200)], ['id' => $id]);
        self::assertSame('expired', $this->json('GET', '/api/v1/payments/'.$id, [], $this->token)['status']);

        $r = $this->webhook(['event' => 'transaction.completed', 'data' => ['id' => 'tx-'.$id, 'reference' => $id, 'status' => 'COMPLETED', 'operatorReference' => 'MP2412']]);
        self::assertSame('applied', $r['status']);
        $s = $this->json('GET', '/api/v1/payments/'.$id, [], $this->token);
        self::assertSame(['confirmed', 'MP2412', true], [$s['status'], $s['operator_ref'], $s['late']]);
        self::assertCount(1, $this->db->fetchFirstColumn("SELECT id FROM alerts WHERE type = 'late_mobile_money'"));

        // Webhook rejoué : sans effet.
        self::assertSame('unchanged', $this->webhook(['data' => ['reference' => $id, 'status' => 'COMPLETED']])['status']);
        self::assertCount(1, $this->db->fetchFirstColumn("SELECT id FROM alerts WHERE type = 'late_mobile_money'"));
    }

    public function testWebhookSignatureAndWindow(): void
    {
        $id = Ids::new();
        $this->pay(id: $id);
        $this->webhook(['data' => ['reference' => $id, 'status' => 'FAILED']], secret: 'mauvais');
        self::assertSame(401, $this->status());
        $this->webhook(['data' => ['reference' => $id, 'status' => 'FAILED']], time() - 400);
        self::assertSame(401, $this->status());
        self::assertSame('applied', $this->webhook(['data' => ['reference' => $id, 'status' => 'FAILED', 'message' => 'Solde insuffisant']])['status']);
        self::assertSame('failed', $this->json('GET', '/api/v1/payments/'.$id, [], $this->token)['status']);
        self::assertSame('ignored', $this->webhook(['data' => ['reference' => Ids::new(), 'status' => 'COMPLETED']])['status']);

        self::assertTrue(OperatorCallbackController::verify('s', '1700000000000', 'sha256='.hash_hmac('sha256', '1700000000000.{}', 's'), '{}', 1700000100));
        self::assertFalse(OperatorCallbackController::verify('', '1700000000', 'x', '{}', 1700000000));
    }

    public function testSungkuAdapterMapsStatusesAndTreats5xxAsUnknown(): void
    {
        $calls = [];
        $http = new MockHttpClient(function (string $method, string $url, array $options) use (&$calls) {
            $calls[] = [$method, $url, $options['headers'], $options['body'] ?? null];

            return match (count($calls)) {
                1 => new MockResponse(json_encode(['data' => ['id' => 'tx1', 'status' => 'PROCESSING']]), ['http_code' => 201]),
                2 => new MockResponse(json_encode(['id' => 'tx1', 'status' => 'COMPLETED', 'operatorReference' => 'OM99']), ['http_code' => 200]),
                3 => new MockResponse('panne', ['http_code' => 502]),
                default => new MockResponse(json_encode(['message' => 'Numéro invalide']), ['http_code' => 400]),
            };
        });
        $g = new SungkuGateway($http, 'https://passerelle.test/v1/', 'cle-de-test');
        $r = $g->requestPayment('ref-1', '+237670000099', 3000, 'Achat Boutique');
        self::assertSame([GatewayResult::PENDING, 'tx1'], [$r->state, $r->transactionId]);
        self::assertSame(['POST', 'https://passerelle.test/v1/deposits'], [$calls[0][0], $calls[0][1]]);
        self::assertContains('X-Api-Key: cle-de-test', $calls[0][2]);
        self::assertSame(['amount' => '3000', 'currency' => 'XAF', 'phoneNumber' => '237670000099', 'reference' => 'ref-1'], array_intersect_key(json_decode($calls[0][3], true), array_flip(['amount', 'currency', 'phoneNumber', 'reference'])));

        $s = $g->status('tx1');
        self::assertSame([GatewayResult::CONFIRMED, 'OM99'], [$s->state, $s->operatorRef]);
        self::assertSame(GatewayResult::UNKNOWN, $g->status('tx1')->state, '5xx : issue indéterminée');
        $f = $g->status('tx1');
        self::assertSame([GatewayResult::FAILED, 'Numéro invalide'], [$f->state, $f->message], '4xx : refus certain');
        self::assertFalse((new SungkuGateway($http, '', ''))->isConfigured());
    }
}
