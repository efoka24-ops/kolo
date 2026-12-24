<?php

namespace App\Sync;

use Doctrine\DBAL\Connection;

/**
 * Contrôle d'intégrité (SC-007, SC-009) : pour chaque téléphone, séquence d'événements continue,
 * chaîne d'empreintes intacte, dernier point reçu cohérent, et tickets de sa série sans trou ni doublon.
 */
final class ChainVerifier
{
    public function __construct(private readonly Connection $db)
    {
    }

    /**
     * @return list<array{device_id: string, shop_id: string, events: int, sales: int, problems: list<string>}>
     */
    public function verify(?string $shopId = null): array
    {
        $devices = null === $shopId
            ? $this->db->fetchAllAssociative('SELECT * FROM devices WHERE shop_id IS NOT NULL ORDER BY shop_id, created_at, id')
            : $this->db->fetchAllAssociative('SELECT * FROM devices WHERE shop_id = ? ORDER BY created_at, id', [$shopId]);

        $report = [];
        foreach ($devices as $d) {
            $problems = [];
            $prev = HashChain::GENESIS;
            $expectedSeq = 1;
            $count = 0;
            foreach ($this->db->iterateAssociative('SELECT event_id, device_seq, type, payload, prev_hash, hash FROM events WHERE device_id = ? ORDER BY device_seq', [$d['id']]) as $e) {
                ++$count;
                $seq = (int) $e['device_seq'];
                if ($seq !== $expectedSeq) {
                    $problems[] = sprintf('séquence : n° %d attendu, n° %d trouvé', $expectedSeq, $seq);
                    $expectedSeq = $seq;
                }
                $hash = HashChain::compute($prev, $e['event_id'], $d['id'], $seq, $e['type'], json_decode($e['payload']));
                if ($e['prev_hash'] !== $prev || $e['hash'] !== $hash) {
                    $problems[] = sprintf('chaîne rompue à l’événement n° %d', $seq);
                    break;
                }
                $prev = $e['hash'];
                ++$expectedSeq;
            }
            if ($count > 0 && (int) $d['last_seq_received'] !== $expectedSeq - 1) {
                $problems[] = sprintf('dernier n° reçu %d, journal jusqu’au n° %d', (int) $d['last_seq_received'], $expectedSeq - 1);
            }
            if ($count > 0 && $d['last_hash'] !== $prev) {
                $problems[] = 'dernière empreinte du téléphone différente du journal';
            }

            $tickets = $this->db->fetchFirstColumn('SELECT ticket_no FROM sales WHERE device_id = ? AND cancels_sale_id IS NULL', [$d['id']]);
            $numbers = [];
            foreach ($tickets as $t) {
                if (!preg_match('/^(.+)-(\d+)$/', (string) $t, $m)) {
                    $problems[] = sprintf('ticket mal formé : %s', $t);
                    continue;
                }
                $numbers[$m[1]][] = (int) $m[2];
            }
            foreach ($numbers as $series => $list) {
                sort($list);
                if (\count($list) !== \count(array_unique($list))) {
                    $problems[] = sprintf('série %s : ticket en double', $series);
                }
                $missing = array_diff(range($list[0], end($list)), $list);
                if ([] !== $missing) {
                    $problems[] = sprintf('série %s : %d ticket(s) manquant(s), dont n° %d', $series, \count($missing), reset($missing));
                }
            }

            $report[] = ['device_id' => $d['id'], 'shop_id' => $d['shop_id'], 'events' => $count, 'sales' => \count($tickets), 'problems' => $problems];
        }

        return $report;
    }
}
