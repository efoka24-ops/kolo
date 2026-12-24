<?php

namespace App\Tests\Api;

use App\Command\VerifyChainCommand;
use App\Http\ApiAuth;
use App\Sync\ChainVerifier;
use App\Tests\KoloTestCase;
use Symfony\Component\Console\Tester\CommandTester;

/**
 * Campagne SC-007 / SC-009 (T098) : 1 000 ventes faites hors ligne sur 3 téléphones par 3 personnes
 * (mobile/test/sync/campaign_1000_sales_test.dart), envoyées en lots alternés, puis le dernier lot
 * de chaque téléphone renvoyé (accusé perdu). Zéro perte, zéro doublon, aucun trou par série,
 * clôtures justes, et kolo:verify-chain au vert ; une altération du journal est détectée.
 */
final class CampaignSyncTest extends KoloTestCase
{
    public function testThousandOfflineSalesOnThreePhones(): void
    {
        $file = dirname(__DIR__).'/fixtures/mobile_campaign_1000.json.gz';
        self::assertFileExists($file, 'Lancer « flutter test » dans mobile/ pour produire le fichier.');
        $fx = json_decode((string) gzdecode((string) file_get_contents($file)), true);
        $now = '2026-12-24T06:00:00.000Z';
        $this->db->insert('users', ['id' => $fx['user_id'], 'email' => 'campagne@example.cm', 'msisdn' => '+237690000998', 'name' => 'Propriétaire', 'status' => 'active', 'locale' => 'fr', 'created_at' => $now]);
        $this->db->insert('shops', ['id' => $fx['shop_id'], 'owner_id' => $fx['user_id'], 'name' => 'Boutique campagne', 'status' => 'active', 'plan_code' => 'grande', 'locale' => 'fr', 'created_at' => $now]);
        $this->db->insert('memberships', ['id' => 'f0000000-0000-4000-8000-000000000098', 'user_id' => $fx['user_id'], 'shop_id' => $fx['shop_id'], 'role' => 'owner', 'can_cancel_sales' => 1, 'status' => 'active', 'created_at' => $now]);
        $this->db->insert('customers', ['id' => $fx['customer_id'], 'shop_id' => $fx['shop_id'], 'name' => 'Client divers', 'is_default' => 1, 'updated_at' => $now]);
        $tokens = [];
        foreach ($fx['devices'] as $i => $d) {
            if ($d['user_id'] !== $fx['user_id']) {
                $this->db->insert('users', ['id' => $d['user_id'], 'msisdn' => sprintf('+23769000099%d', $i), 'name' => 'Caissier '.$i, 'status' => 'active', 'locale' => 'fr', 'created_at' => $now]);
                $this->db->insert('memberships', ['id' => sprintf('f0000000-0000-4000-8000-00000000099%d', $i), 'user_id' => $d['user_id'], 'shop_id' => $fx['shop_id'], 'role' => 'cashier', 'can_cancel_sales' => 0, 'status' => 'active', 'created_at' => $now]);
            }
            $this->db->insert('devices', ['id' => $d['device_id'], 'user_id' => $d['user_id'], 'shop_id' => $fx['shop_id'], 'platform' => 'android', 'series_prefix' => $d['series_prefix'], 'created_at' => $now]);
            $tokens[$d['device_id']] = (new ApiAuth($this->db))->issue($d['user_id'], $d['device_id']);
        }
        $push = function (array $d, array $events) use ($tokens): array {
            $this->client->request('POST', '/api/v1/sync/push', [], [], [
                'CONTENT_TYPE' => 'application/json', 'HTTP_AUTHORIZATION' => 'Bearer '.$tokens[$d['device_id']],
            ], json_encode(['device_id' => $d['device_id'], 'events' => $events], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
            $res = json_decode((string) $this->client->getResponse()->getContent(), true);
            self::assertSame(200, $this->status(), json_encode($res));

            return array_values(array_unique(array_column($res['acks'], 'status')));
        };

        $start = microtime(true);
        $rounds = max(array_map(fn (array $d) => \count($d['pushes']), $fx['devices']));
        for ($r = 0; $r < $rounds; ++$r) {
            foreach ($fx['devices'] as $d) {
                if (isset($d['pushes'][$r])) {
                    self::assertSame(['applied'], $push($d, $d['pushes'][$r]));
                }
            }
        }
        foreach ($fx['devices'] as $d) {
            self::assertSame(['duplicate'], $push($d, end($d['pushes'])), 'renvoi reconnu, rien en double');
        }
        $elapsed = microtime(true) - $start;

        $expectedEvents = array_sum(array_column($fx['devices'], 'events'));
        self::assertSame($expectedEvents, (int) $this->db->fetchOne('SELECT COUNT(*) FROM events'), 'zéro perte, zéro doublon');
        self::assertSame(1000, (int) $this->db->fetchOne('SELECT COUNT(*) FROM sales'));
        foreach ($fx['devices'] as $d) {
            self::assertSame($d['sales'], (int) $this->db->fetchOne('SELECT COUNT(*) FROM sales WHERE device_id = ?', [$d['device_id']]));
        }
        self::assertSame(3, (int) $this->db->fetchOne("SELECT COUNT(*) FROM cash_sessions WHERE status = 'closed' AND gap = 0"), 'trois clôtures justes');
        self::assertSame(0, (int) $this->db->fetchOne("SELECT COUNT(*) FROM devices WHERE status <> 'active'"));
        self::assertLessThan(120, $elapsed, 'synchro de 1 000 ventes en moins de 2 minutes');

        $report = (new ChainVerifier($this->db))->verify($fx['shop_id']);
        self::assertCount(3, $report);
        foreach ($report as $r) {
            self::assertSame([], $r['problems'], $r['device_id']);
        }
        $cmd = new CommandTester(new VerifyChainCommand(new ChainVerifier($this->db)));
        self::assertSame(0, $cmd->execute(['--shop' => $fx['shop_id']]));
        self::assertStringContainsString('3 téléphone(s) vérifié(s), 0 avec un problème.', $cmd->getDisplay());

        // Altération : une vente modifiée en base, un ticket supprimé.
        $victim = $fx['devices'][1]['device_id'];
        $this->db->executeStatement("UPDATE events SET payload = REPLACE(payload, '\"total\":', '\"total\":1') WHERE device_id = ? AND device_seq = 10", [$victim]);
        $this->db->executeStatement('DELETE FROM sales WHERE device_id = ? AND ticket_no = ?', [$victim, $fx['devices'][1]['series_prefix'].'-000050']);
        self::assertSame(1, $cmd->execute(['--shop' => $fx['shop_id']]));
        $out = $cmd->getDisplay();
        self::assertStringContainsString('chaîne rompue à l’événement n° 10', $out);
        self::assertStringContainsString('ticket(s) manquant(s), dont n° 50', $out);
    }
}
