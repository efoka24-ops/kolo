<?php

namespace App\Tests\Api;

use App\Http\ApiAuth;
use App\Tests\KoloTestCase;

/**
 * Contrat téléphone ↔ serveur : rejoue les événements produits par l'application Flutter
 * (mobile/test/features/services_test.dart, parcours « jour 1 ») et vérifie que le serveur
 * accepte chaque empreinte et projette le même état que le téléphone.
 */
final class MobileContractTest extends KoloTestCase
{
    public function testServerAcceptsEventsProducedByTheApp(): void
    {
        $file = dirname(__DIR__).'/fixtures/mobile_day_one.json';
        self::assertFileExists($file, 'Lancer « flutter test » dans mobile/ pour produire le fichier.');
        $fx = json_decode((string) file_get_contents($file), true);
        $now = '2026-12-10T08:00:00.000Z';
        $this->db->insert('users', ['id' => $fx['user_id'], 'email' => 'owner@example.cm', 'msisdn' => '+237690000555', 'name' => 'Propriétaire', 'status' => 'active', 'locale' => 'fr', 'created_at' => $now]);
        $this->db->insert('shops', ['id' => $fx['shop_id'], 'owner_id' => $fx['user_id'], 'name' => 'Épicerie Bello', 'status' => 'active', 'plan_code' => 'basique', 'locale' => 'fr', 'created_at' => $now]);
        $this->db->insert('memberships', ['id' => 'f0000000-0000-4000-8000-000000000001', 'user_id' => $fx['user_id'], 'shop_id' => $fx['shop_id'], 'role' => 'owner', 'can_cancel_sales' => 1, 'status' => 'active', 'created_at' => $now]);
        $this->db->insert('devices', ['id' => $fx['device_id'], 'user_id' => $fx['user_id'], 'shop_id' => $fx['shop_id'], 'platform' => 'android', 'series_prefix' => 'C01', 'created_at' => $now]);
        $this->db->insert('customers', ['id' => $fx['default_customer_id'], 'shop_id' => $fx['shop_id'], 'name' => 'Client divers', 'is_default' => 1, 'updated_at' => $now]);
        $token = (new ApiAuth($this->db))->issue($fx['user_id'], $fx['device_id']);

        // Corps envoyé tel que le téléphone l'envoie (objets JSON conservés).
        $this->client->request('POST', '/api/v1/sync/push', [], [], [
            'CONTENT_TYPE' => 'application/json', 'HTTP_AUTHORIZATION' => 'Bearer '.$token,
        ], json_encode(['device_id' => $fx['device_id'], 'events' => $fx['events']], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
        $r = json_decode((string) $this->client->getResponse()->getContent(), true);
        self::assertSame(200, $this->status(), json_encode($r));
        foreach ($r['acks'] as $ack) {
            self::assertSame('applied', $ack['status'], json_encode($ack));
        }
        self::assertCount(count($fx['events']), $r['acks']);

        self::assertSame(5, (int) $this->db->fetchOne('SELECT COUNT(*) FROM products'));
        self::assertSame('18.000', $this->db->fetchOne("SELECT stock_qty FROM products WHERE name = 'Riz parfumé 1 kg'"));
        $sale = $this->db->fetchAssociative('SELECT * FROM sales');
        self::assertSame('C01-000001', $sale['ticket_no']);
        self::assertSame(2400, (int) $sale['total']);
        $session = $this->db->fetchAssociative('SELECT * FROM cash_sessions');
        self::assertSame('closed', $session['status']);
        self::assertSame(52400, (int) $session['theoretical']);
        self::assertSame(0, (int) $session['gap']);
        self::assertSame(0, (int) $this->db->fetchOne('SELECT COUNT(*) FROM alerts'));
        self::assertSame(count($fx['events']), (int) $this->db->fetchOne('SELECT last_seq_received FROM devices'));
        unset($r);
        self::assertTrue(CanonicalJson::encode([]) === '[]');
    }
}
