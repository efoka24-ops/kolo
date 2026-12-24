<?php

namespace App\Tests\Api;

use App\Support\Ids;
use App\Tests\KoloTestCase;

/** Équipe : création, code d'activation, désactivation (US7). */
final class TeamTest extends KoloTestCase
{
    private string $token;
    private string $owner;
    private string $device;
    private string $shop;

    protected function setUp(): void
    {
        parent::setUp();
        [$this->token, $this->owner, $this->device, $this->shop] = $this->owner();
    }

    /** @return array{0: string, 1: string, 2: array} membership, user, accusé */
    private function add(array $over = []): array
    {
        $p = $over + ['membership_id' => Ids::new(), 'user_id' => Ids::new(), 'user_name' => 'Bob', 'user_msisdn' => '+237670000002', 'role' => 'cashier'];
        $r = $this->push($this->token, $this->device, [$this->event($this->device, $this->shop, $this->owner, 'membership.created', $p)]);

        return [$p['membership_id'], $p['user_id'], $r['acks'][0]];
    }

    private function code(string $membership): array
    {
        return $this->json('POST', "/api/v1/memberships/$membership/activation-code", [], $this->token);
    }

    private function activate(string $code, string $msisdn = '+237670000002', ?string $device = null): array
    {
        return $this->json('POST', '/api/v1/auth/activate', ['msisdn' => $msisdn, 'code' => $code, 'device' => ['device_id' => $device ?? Ids::new(), 'platform' => 'android', 'app_version' => '1.0.0']]);
    }

    public function testCashierActivatesWithCodeThenIsDisabled(): void
    {
        [$m, $user, $ack] = $this->add(['user_email' => 'bob@example.cm']);
        self::assertSame('applied', $ack['status']);
        $c = $this->code($m);
        self::assertSame(201, $this->status());
        self::assertSame('owner_screen', $c['channel']);
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM outgoing_mails WHERE template = 'welcome' AND status = 'sent'"));

        $s = $this->activate($c['code']);
        self::assertSame(200, $this->status(), json_encode($s));
        self::assertSame($user, $s['user']['id']);
        self::assertSame('cashier', $s['memberships'][0]['role']);
        self::assertSame('C02', $s['device']['series_prefix']);
        $this->activate($c['code']);
        self::assertSame(422, $this->status(), 'usage unique');

        // Les téléphones reçoivent le nom, pas le numéro.
        $pull = json_encode($this->json('GET', '/api/v1/sync/pull', [], $s['token']));
        self::assertStringContainsString('Bob', $pull);
        self::assertStringNotContainsString('670000002', $pull);

        $this->json('POST', "/api/v1/memberships/$m/activation-code", [], $s['token']);
        self::assertSame(403, $this->status(), 'réservé au propriétaire');

        $r = $this->push($this->token, $this->device, [$this->event($this->device, $this->shop, $this->owner, 'membership.disabled', ['membership_id' => $m])]);
        self::assertSame('applied', $r['acks'][0]['status']);
        $this->json('GET', '/api/v1/sync/pull', [], $s['token']);
        self::assertContains($this->status(), [401, 403]);
        $this->code($m);
        self::assertSame(409, $this->status());
    }

    public function testActivationCodeLocksAfterFiveWrongTries(): void
    {
        [$m] = $this->add();
        $code = $this->code($m)['code'];
        $wrong = '000000' === $code ? '000001' : '000000';
        for ($i = 0; $i < 5; ++$i) {
            $this->activate($wrong);
            self::assertSame(422, $this->status());
        }
        self::assertSame('code_locked', $this->activate($code)['code'], 'même le bon code est refusé');
        self::assertSame(0, (int) $this->db->fetchOne('SELECT COUNT(*) FROM api_tokens t WHERE t.user_id <> ?', [$this->owner]));
    }

    public function testNewCodeCancelsThePreviousOne(): void
    {
        [$m] = $this->add();
        $old = $this->code($m)['code'];
        $new = $this->code($m)['code'];
        $this->activate($new);
        self::assertSame(200, $this->status());
        $this->activate($old);
        self::assertSame(422, $this->status());
    }

    public function testExistingAccountCannotBeTakenOver(): void
    {
        [, $victim] = $this->signup('victime@example.cm', '+237690000077');
        self::assertSame('rejected', $this->add(['user_msisdn' => '+237690000077'])[2]['status']);
        self::assertSame('rejected', $this->add(['user_id' => $victim])[2]['status']);
        self::assertSame('rejected', $this->add(['user_email' => 'victime@example.cm'])[2]['status']);
        self::assertSame(1, (int) $this->db->fetchOne('SELECT COUNT(*) FROM memberships WHERE shop_id = ?', [$this->shop]));
    }

    public function testCashierCannotManageTheTeamEvenPosingAsOwner(): void
    {
        [$m, $user] = $this->add();
        $device = Ids::new();
        $s = $this->activate($this->code($m)['code'], device: $device);
        $p = ['membership_id' => Ids::new(), 'user_id' => Ids::new(), 'user_name' => 'Eve', 'user_msisdn' => '+237670000009', 'role' => 'manager'];
        $r = $this->push($s['token'], $device, [
            $this->event($device, $this->shop, $user, 'membership.created', $p),
            $this->event($device, $this->shop, $this->owner, 'membership.created', $p),
        ]);
        self::assertSame(['rejected', 'rejected'], array_column($r['acks'], 'status'));
    }

    public function testOwnerIsAlertedAtTheTenthWrongPin(): void
    {
        $fail = fn (int $n): array => $this->event($this->device, $this->shop, $this->owner, 'pin.failed', ['user_id' => $this->owner, 'count' => $n]);
        $r = $this->push($this->token, $this->device, array_map($fail, range(1, 9)));
        self::assertSame(0, (int) $this->db->fetchOne('SELECT COUNT(*) FROM alerts'));
        self::assertSame(['applied'], array_values(array_unique(array_column($r['acks'], 'status'))));
        $r = $this->push($this->token, $this->device, [$fail(10)]);
        self::assertSame('flagged', $r['acks'][0]['status']);
        self::assertSame('pin_failures', $this->db->fetchOne('SELECT type FROM alerts'));
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM outgoing_mails WHERE template = 'alert'"));
    }

    public function testNoCashierLimitAndOwnerProtected(): void
    {
        [$m] = $this->add();
        self::assertSame('applied', $this->add(['user_msisdn' => '+237670000003'])[2]['status'], 'plus de limite de caissiers (spec 002)');
        self::assertSame('applied', $this->add(['user_msisdn' => '+237670000004', 'role' => 'manager'])[2]['status']);
        self::assertSame('rejected', $this->add(['user_msisdn' => '+237670000005', 'role' => 'owner'])[2]['status']);
        $mine = $this->db->fetchOne("SELECT id FROM memberships WHERE shop_id = ? AND role = 'owner'", [$this->shop]);
        $r = $this->push($this->token, $this->device, [
            $this->event($this->device, $this->shop, $this->owner, 'membership.disabled', ['membership_id' => $mine]),
            $this->event($this->device, $this->shop, $this->owner, 'membership.disabled', ['membership_id' => $m]),
            $this->event($this->device, $this->shop, $this->owner, 'membership.enabled', ['membership_id' => $m]),
        ]);
        self::assertSame(['rejected', 'applied', 'applied'], array_column($r['acks'], 'status'));
    }
}
