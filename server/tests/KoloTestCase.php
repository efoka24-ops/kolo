<?php

namespace App\Tests;

use App\Db\PlanSeeder;
use App\Db\SchemaUpdater;
use App\Support\Ids;
use App\Sync\CanonicalJson;
use App\Sync\HashChain;
use Doctrine\DBAL\Connection;
use Symfony\Bundle\FrameworkBundle\KernelBrowser;
use Symfony\Bundle\FrameworkBundle\Test\WebTestCase;

/** Base des tests d'API : base SQLite neuve à chaque test, outils d'inscription et de synchro. */
abstract class KoloTestCase extends WebTestCase
{
    protected KernelBrowser $client;
    protected Connection $db;

    /** @var array<string, array{seq: int, hash: string}> chaîne locale de chaque téléphone simulé */
    private array $chains = [];

    protected function setUp(): void
    {
        $file = dirname(__DIR__).'/var/test.db';
        if (is_file($file)) {
            unlink($file);
        }
        $this->client = static::createClient();
        $this->client->disableReboot();
        $this->db = static::getContainer()->get(Connection::class);
        (new SchemaUpdater($this->db))->update();
        (new PlanSeeder($this->db))->seed();
        $this->chains = [];
    }

    protected function json(string $method, string $uri, array $body = [], ?string $token = null, array $headers = []): array
    {
        $server = ['CONTENT_TYPE' => 'application/json', 'HTTP_ACCEPT' => 'application/json', 'HTTP_ACCEPT_LANGUAGE' => 'fr-CM,fr;q=0.9'];
        if (null !== $token) {
            $server['HTTP_AUTHORIZATION'] = 'Bearer '.$token;
        }
        foreach ($headers as $k => $v) {
            $server['HTTP_'.strtoupper(str_replace('-', '_', $k))] = $v;
        }
        $this->client->request($method, $uri, [], [], $server, 'GET' === $method ? null : json_encode($body, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
        $content = (string) $this->client->getResponse()->getContent();

        return '' === $content ? [] : (json_decode($content, true) ?? []);
    }

    protected function status(): int
    {
        return $this->client->getResponse()->getStatusCode();
    }

    /** Inscrit un propriétaire et renvoie [token, user_id, device_id]. */
    protected function signup(string $email = 'awa@example.cm', string $msisdn = '+237690000001'): array
    {
        $deviceId = Ids::new();
        $code = $this->json('POST', '/api/v1/auth/code', ['email' => $email, 'msisdn' => $msisdn, 'purpose' => 'signup', 'device_id' => $deviceId]);
        self::assertSame(201, $this->status(), json_encode($code));
        $session = $this->json('POST', '/api/v1/auth/signup', [
            'challenge_id' => $code['challenge_id'], 'code' => $code['code'], 'name' => 'Awa Ndzana',
            'email' => $email, 'msisdn' => $msisdn, 'password' => 'motdepasse-solide',
            'device' => ['device_id' => $deviceId, 'platform' => 'android', 'app_version' => '1.0.0', 'label' => 'Tecno Spark'],
        ]);
        self::assertSame(201, $this->status(), json_encode($session));

        return [$session['token'], $session['user']['id'], $deviceId];
    }

    /** Inscrit un propriétaire et crée son commerce. Renvoie [token, user_id, device_id, shop_id, default_customer_id]. */
    protected function owner(string $email = 'awa@example.cm', string $msisdn = '+237690000001'): array
    {
        [$token, $userId, $deviceId] = $this->signup($email, $msisdn);
        $shopId = Ids::new();
        $shop = $this->json('POST', '/api/v1/shops', ['shop_id' => $shopId, 'name' => 'Boutique Awa', 'sector' => 'alimentation', 'address' => 'Mokolo, Yaoundé', 'locale' => 'fr'], $token);
        self::assertSame(201, $this->status(), json_encode($shop));

        return [$token, $userId, $deviceId, $shopId, $shop['default_customer_id']];
    }

    /** Construit un événement chaîné pour le téléphone donné. */
    protected function event(string $deviceId, string $shopId, string $userId, string $type, array $payload, ?string $sessionId = null): array
    {
        $chain = $this->chains[$deviceId] ?? ['seq' => 0, 'hash' => HashChain::GENESIS];
        $seq = $chain['seq'] + 1;
        $eventId = Ids::new();
        $hash = HashChain::compute($chain['hash'], $eventId, $deviceId, $seq, $type, $payload);
        $this->chains[$deviceId] = ['seq' => $seq, 'hash' => $hash];
        $e = [
            'event_id' => $eventId, 'shop_id' => $shopId, 'device_seq' => $seq, 'type' => $type,
            'occurred_at' => gmdate('Y-m-d\TH:i:s.000\Z'), 'user_id' => $userId,
            'payload' => $payload, 'prev_hash' => $chain['hash'], 'hash' => $hash,
        ];
        if (null !== $sessionId) {
            $e['session_id'] = $sessionId;
        }

        return $e;
    }

    protected function push(string $token, string $deviceId, array $events): array
    {
        $this->client->request('POST', '/api/v1/sync/push', [], [], [
            'CONTENT_TYPE' => 'application/json', 'HTTP_AUTHORIZATION' => 'Bearer '.$token,
        ], CanonicalJson::encode(['device_id' => $deviceId, 'events' => $events]));

        return json_decode((string) $this->client->getResponse()->getContent(), true) ?? [];
    }

    /** @return array<string, string> event_id => statut */
    protected static function statuses(array $response): array
    {
        return array_column($response['acks'] ?? [], 'status', 'event_id');
    }
}
