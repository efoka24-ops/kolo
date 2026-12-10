<?php

namespace App\Tests\Api;

use App\Support\Ids;
use App\Tests\KoloTestCase;

final class AuthTest extends KoloTestCase
{
    public function testSignupWithCodeShownOnScreen(): void
    {
        [$token, $userId] = $this->signup();
        self::assertMatchesRegularExpression('/^[a-f0-9]{64}$/', $token);
        $me = $this->json('GET', '/api/v1/me', [], $token);
        self::assertSame(200, $this->status());
        self::assertSame($userId, $me['user']['id']);
        self::assertSame([], $me['memberships']);
        // Un e-mail de bienvenue est journalisé, sans l'adresse en clair.
        $mail = $this->db->fetchAssociative('SELECT * FROM outgoing_mails');
        self::assertSame('signup_confirmed', $mail['template']);
        self::assertStringNotContainsString('awa@', json_encode($mail));
    }

    public function testCodeRefusedWhenEmailOrNumberTaken(): void
    {
        $this->signup();
        $this->json('POST', '/api/v1/auth/code', ['email' => 'AWA@example.cm', 'msisdn' => '+237690000099', 'purpose' => 'signup', 'device_id' => Ids::new()]);
        self::assertSame(409, $this->status());
        $this->json('POST', '/api/v1/auth/code', ['email' => 'autre@example.cm', 'msisdn' => '690 00 00 01', 'purpose' => 'signup', 'device_id' => Ids::new()]);
        self::assertSame(409, $this->status());
    }

    public function testWrongOrReusedCodeIsRejected(): void
    {
        $deviceId = Ids::new();
        $code = $this->json('POST', '/api/v1/auth/code', ['email' => 'bob@example.cm', 'msisdn' => '+237670000002', 'purpose' => 'signup', 'device_id' => $deviceId]);
        $body = [
            'challenge_id' => $code['challenge_id'], 'code' => '000000' === $code['code'] ? '000001' : '000000', 'name' => 'Bob',
            'email' => 'bob@example.cm', 'msisdn' => '+237670000002', 'password' => 'motdepasse-solide',
            'device' => ['device_id' => $deviceId, 'platform' => 'android', 'app_version' => '1.0.0'],
        ];
        $r = $this->json('POST', '/api/v1/auth/signup', $body);
        self::assertSame(422, $this->status());
        self::assertSame('code_invalid', $r['code']);

        $body['code'] = $code['code'];
        $this->json('POST', '/api/v1/auth/signup', $body);
        self::assertSame(201, $this->status());
        $this->json('POST', '/api/v1/auth/signup', $body);
        self::assertSame(422, $this->status());
    }

    public function testCodeRequestsAreLimitedPerDevice(): void
    {
        $deviceId = Ids::new();
        for ($i = 1; $i <= 5; ++$i) {
            $this->json('POST', '/api/v1/auth/code', ['email' => "u$i@example.cm", 'msisdn' => '+23769000010'.$i, 'purpose' => 'signup', 'device_id' => $deviceId]);
            self::assertSame(201, $this->status());
        }
        $this->json('POST', '/api/v1/auth/code', ['email' => 'u6@example.cm', 'msisdn' => '+237690000106', 'purpose' => 'signup', 'device_id' => $deviceId]);
        self::assertSame(429, $this->status());
    }

    public function testLoginOnNewPhone(): void
    {
        [, $userId] = $this->owner();
        $phone = Ids::new();
        $code = $this->json('POST', '/api/v1/auth/code', ['email' => 'awa@example.cm', 'purpose' => 'new_device', 'device_id' => $phone]);
        $device = ['device_id' => $phone, 'platform' => 'android', 'app_version' => '1.0.0'];

        $this->json('POST', '/api/v1/auth/login', ['email' => 'awa@example.cm', 'password' => 'faux-mot-de-passe', 'challenge_id' => $code['challenge_id'], 'code' => $code['code'], 'device' => $device]);
        self::assertSame(401, $this->status());

        $s = $this->json('POST', '/api/v1/auth/login', ['email' => 'awa@example.cm', 'password' => 'motdepasse-solide', 'challenge_id' => $code['challenge_id'], 'code' => $code['code'], 'device' => $device]);
        self::assertSame(200, $this->status(), json_encode($s));
        self::assertSame($userId, $s['user']['id']);
        self::assertSame('owner', $s['memberships'][0]['role']);
        self::assertSame('C02', $s['device']['series_prefix']);
    }

    public function testPasswordResetAnswersTheSameForUnknownEmail(): void
    {
        $this->signup();
        $a = $this->json('POST', '/api/v1/auth/password-reset', ['email' => 'awa@example.cm']);
        self::assertSame(202, $this->status());
        $b = $this->json('POST', '/api/v1/auth/password-reset', ['email' => 'inconnu@example.cm']);
        self::assertSame(202, $this->status());
        self::assertSame($a, $b);
        self::assertSame(1, (int) $this->db->fetchOne('SELECT COUNT(*) FROM password_resets'));
    }

    public function testShopCreationMakesOwnerSeriesAndDefaultCustomer(): void
    {
        [$token, , $deviceId, $shopId, $customerId] = $this->owner();
        self::assertSame('C01', $this->db->fetchOne('SELECT series_prefix FROM devices WHERE id = ?', [$deviceId]));
        self::assertSame('Client divers', $this->db->fetchOne('SELECT name FROM customers WHERE id = ?', [$customerId]));
        self::assertSame('owner', $this->db->fetchOne('SELECT role FROM memberships WHERE shop_id = ?', [$shopId]));
        // Second commerce : réservé au palier Premium.
        $this->json('POST', '/api/v1/shops', ['shop_id' => Ids::new(), 'name' => 'Deuxième', 'sector' => 'mode', 'locale' => 'fr'], $token);
        self::assertSame(409, $this->status()); // téléphone déjà rattaché
    }

    public function testApiRequiresToken(): void
    {
        $r = $this->json('GET', '/api/v1/me');
        self::assertSame(401, $this->status());
        self::assertSame('unauthenticated', $r['code']);
    }
}
