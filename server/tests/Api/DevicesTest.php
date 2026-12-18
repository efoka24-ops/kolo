<?php

namespace App\Tests\Api;

use App\Support\Ids;
use App\Tests\KoloTestCase;

/** Onglet « Appareils » : téléphones de la boutique, séries de tickets, dernière synchro (T097). */
final class DevicesTest extends KoloTestCase
{
    public function testOwnerSeesEachPhoneWithItsSeriesAndLastSync(): void
    {
        [$token, $owner, $device, $shop] = $this->owner();
        $session = Ids::new();
        $ack = $this->push($token, $device, [
            $this->event($device, $shop, $owner, 'cash_session.opened', ['session_id' => $session, 'opening_float' => 0], $session),
        ]);
        self::assertSame('applied', $ack['acks'][0]['status']);
        // Les ventes elles-mêmes sont testées ailleurs : ici on veut seulement le dernier ticket de la série.
        foreach (['C01-000001', 'C01-000002', 'A-C01-000001'] as $i => $no) {
            $this->db->insert('sales', [
                'id' => Ids::new(), 'shop_id' => $shop, 'session_id' => $session, 'device_id' => $device, 'user_id' => $owner,
                'ticket_no' => $no, 'subtotal' => 100, 'total' => 100, 'status' => 2 === $i ? 'reversal' : 'validated',
                'occurred_at' => '2026-12-18T09:0'.$i.':00.000Z',
            ]);
        }

        // Un second téléphone, jamais synchronisé, d'une autre boutique : invisible.
        [$other] = $this->owner('ben@example.cm', '+237690000009');

        $list = $this->json('GET', '/api/v1/devices', [], $token);
        self::assertSame(200, $this->status(), json_encode($list));
        self::assertCount(1, $list['devices']);
        $d = $list['devices'][0];
        self::assertSame($device, $d['device_id']);
        self::assertTrue($d['this_phone']);
        self::assertSame('C01', $d['series_prefix']);
        self::assertSame('open', $d['series_status']);
        self::assertSame('active', $d['status']);
        self::assertNotNull($d['last_sync_at']);
        self::assertSame('android', $d['platform']);
        self::assertSame('Awa Ndzana', $d['user_name']);
        self::assertSame('Tecno Spark', $d['label']);
        self::assertSame(1, $d['last_seq']);
        self::assertSame('C01-000002', $d['last_ticket_no']);
        self::assertSame(2, $d['tickets'], 'les contre-passations ne comptent pas');
        self::assertArrayNotHasKey('last_hash', $d);
        self::assertStringNotContainsString('+237', json_encode($list), 'pas de numéro de téléphone');

        $theirs = fn () => $this->json('GET', '/api/v1/devices', [], $other)['devices'][0];
        self::assertNull($theirs()['last_sync_at'], 'rien envoyé ni reçu');
        $this->json('GET', '/api/v1/sync/pull', [], $other);
        self::assertSame(200, $this->status());
        self::assertNotNull($theirs()['last_sync_at'], 'recevoir compte aussi comme une synchro');
    }

    public function testCashierCannotListDevices(): void
    {
        [$token, $owner, $device, $shop] = $this->owner();
        $p = ['membership_id' => Ids::new(), 'user_id' => Ids::new(), 'user_name' => 'Bob', 'user_msisdn' => '+237670000002', 'role' => 'cashier'];
        $this->push($token, $device, [$this->event($device, $shop, $owner, 'membership.created', $p)]);
        $code = $this->json('POST', "/api/v1/memberships/{$p['membership_id']}/activation-code", [], $token)['code'];
        $bob = $this->json('POST', '/api/v1/auth/activate', ['msisdn' => '+237670000002', 'code' => $code, 'device' => ['device_id' => Ids::new(), 'platform' => 'android', 'app_version' => '1.2.2']]);

        $this->json('GET', '/api/v1/devices', [], $bob['token']);
        self::assertSame(403, $this->status());

        $this->json('GET', '/api/v1/devices');
        self::assertSame(401, $this->status());
    }
}
