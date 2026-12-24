<?php

namespace App\Tests\Api;

use App\Http\ApiAuth;
use App\Sync\HashChain;
use App\Tests\KoloTestCase;

/**
 * Sortie de phase 0 (T035) : deux téléphones hors ligne créent chacun 50 événements puis synchronisent.
 * Les envois viennent de l'application elle-même (mobile/test/sync/two_devices_test.dart) et sont rejoués
 * en alternant les téléphones, une seconde fois ensuite (renvoi après coupure) : le serveur doit garder
 * exactement 100 événements, une séquence continue par téléphone et une chaîne d'empreintes valide.
 */
final class TwoDevicesSyncTest extends KoloTestCase
{
    public function testTwoOfflinePhonesSyncWithoutLossOrDuplicate(): void
    {
        $file = dirname(__DIR__).'/fixtures/mobile_two_devices.json';
        self::assertFileExists($file, 'Lancer « flutter test » dans mobile/ pour produire le fichier.');
        $fx = json_decode((string) file_get_contents($file), true);
        $now = '2026-12-24T07:00:00.000Z';
        $this->db->insert('users', ['id' => $fx['user_id'], 'email' => 'deux@example.cm', 'msisdn' => '+237690000777', 'name' => 'Propriétaire', 'status' => 'active', 'locale' => 'fr', 'created_at' => $now]);
        $this->db->insert('shops', ['id' => $fx['shop_id'], 'owner_id' => $fx['user_id'], 'name' => 'Boutique deux téléphones', 'status' => 'active', 'plan_code' => 'petite', 'locale' => 'fr', 'created_at' => $now]);
        $this->db->insert('memberships', ['id' => 'f0000000-0000-4000-8000-000000000002', 'user_id' => $fx['user_id'], 'shop_id' => $fx['shop_id'], 'role' => 'owner', 'can_cancel_sales' => 1, 'status' => 'active', 'created_at' => $now]);
        $tokens = [];
        foreach ($fx['devices'] as $i => $d) {
            $this->db->insert('devices', ['id' => $d['device_id'], 'user_id' => $fx['user_id'], 'shop_id' => $fx['shop_id'], 'platform' => 'android', 'series_prefix' => sprintf('C%02d', $i + 1), 'created_at' => $now]);
            $tokens[$d['device_id']] = (new ApiAuth($this->db))->issue($fx['user_id'], $d['device_id']);
        }

        // Envois alternés A, B, A, B… puis tout renvoyé une seconde fois (accusé perdu par le réseau).
        $rounds = max(array_map(fn (array $d) => \count($d['pushes']), $fx['devices']));
        foreach (['applied', 'duplicate'] as $expected) {
            for ($r = 0; $r < $rounds; ++$r) {
                foreach ($fx['devices'] as $d) {
                    if (!isset($d['pushes'][$r])) {
                        continue;
                    }
                    $this->client->request('POST', '/api/v1/sync/push', [], [], [
                        'CONTENT_TYPE' => 'application/json', 'HTTP_AUTHORIZATION' => 'Bearer '.$tokens[$d['device_id']],
                    ], json_encode(['device_id' => $d['device_id'], 'events' => $d['pushes'][$r]], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
                    $res = json_decode((string) $this->client->getResponse()->getContent(), true);
                    self::assertSame(200, $this->status(), json_encode($res));
                    self::assertSame([$expected], array_values(array_unique(array_column($res['acks'], 'status'))));
                }
            }
        }

        self::assertSame(100, (int) $this->db->fetchOne('SELECT COUNT(*) FROM events'));
        self::assertSame(100, (int) $this->db->fetchOne('SELECT COUNT(*) FROM categories'));
        foreach ($fx['devices'] as $d) {
            $rows = $this->db->fetchAllAssociative('SELECT * FROM events WHERE device_id = ? ORDER BY device_seq', [$d['device_id']]);
            self::assertSame(range(1, 50), array_map('intval', array_column($rows, 'device_seq')), 'séquence continue');
            $prev = HashChain::GENESIS;
            foreach ($rows as $e) {
                self::assertSame($prev, $e['prev_hash']);
                self::assertSame(HashChain::compute($prev, $e['event_id'], $d['device_id'], (int) $e['device_seq'], $e['type'], json_decode($e['payload'])), $e['hash'], 'chaîne valide');
                $prev = $e['hash'];
            }
            self::assertSame(50, (int) $this->db->fetchOne('SELECT last_seq_received FROM devices WHERE id = ?', [$d['device_id']]));
            self::assertSame($prev, $this->db->fetchOne('SELECT last_hash FROM devices WHERE id = ?', [$d['device_id']]));
        }
        self::assertSame(0, (int) $this->db->fetchOne('SELECT COUNT(*) FROM alerts'));
        self::assertSame(0, (int) $this->db->fetchOne("SELECT COUNT(*) FROM devices WHERE status <> 'active'"));
    }
}
