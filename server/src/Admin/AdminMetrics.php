<?php

namespace App\Admin;

use App\Billing\SubscriptionService;
use App\Support\Rules;
use Doctrine\DBAL\Connection;

/**
 * Indicateurs de la « Vue d'ensemble » (T146), calculés depuis les tables : commerces actifs,
 * nouveaux, payants, revenu, encaissé, annulations, inscriptions par semaine, entonnoir
 * d'activation, santé de la synchro, moyens de paiement, choses à traiter.
 * Agrégats seulement : aucune donnée client ni détail de vente n'en sort.
 * Les jours et semaines suivent l'heure du Cameroun (Africa/Douala).
 */
final class AdminMetrics
{
    public const PERIODS = ['semaine' => 'Semaine', 'mois' => 'Mois', 'lancement' => 'Depuis le lancement'];
    private const MONTHS = [1 => 'janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'];

    public function __construct(private readonly Connection $db)
    {
    }

    /** @return array{from: ?string, to: string, prevFrom: ?string, label: string, prevLabel: ?string} bornes UTC */
    public function bounds(string $period, ?\DateTimeImmutable $now = null): array
    {
        $tz = new \DateTimeZone('Africa/Douala');
        $now = ($now ?? new \DateTimeImmutable('now'))->setTimezone($tz);
        $utc = fn (\DateTimeImmutable $d) => $d->setTimezone(new \DateTimeZone('UTC'))->format('Y-m-d\TH:i:s.v\Z');

        return match ($period) {
            'semaine' => [
                'from' => $utc($now->modify('-7 days')), 'to' => $utc($now), 'prevFrom' => $utc($now->modify('-14 days')),
                'label' => '7 derniers jours', 'prevLabel' => 'la semaine d’avant',
            ],
            'lancement' => ['from' => null, 'to' => $utc($now), 'prevFrom' => null, 'label' => 'depuis le lancement', 'prevLabel' => null],
            default => [
                'from' => $utc($now->modify('first day of this month')->setTime(0, 0)), 'to' => $utc($now),
                'prevFrom' => $utc($now->modify('first day of last month')->setTime(0, 0)),
                'label' => self::MONTHS[(int) $now->format('n')].' '.$now->format('Y'),
                'prevLabel' => self::MONTHS[(int) $now->modify('first day of last month')->format('n')],
            ],
        };
    }

    public function overview(string $period, ?\DateTimeImmutable $now = null): array
    {
        $b = $this->bounds($period, $now);
        $from = $b['from'] ?? '0000';
        $nowUtc = $b['to'];
        $activeNow = $this->activeShops($from, $nowUtc);
        $activePrev = null === $b['prevFrom'] ? null : $this->activeShops($b['prevFrom'], $from);

        $sales = $this->db->fetchAssociative(
            "SELECT SUM(CASE WHEN status = 'validated' THEN total ELSE 0 END) AS cashed,
                    SUM(CASE WHEN status = 'validated' THEN 1 ELSE 0 END) AS validated,
                    SUM(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END) AS cancelled
               FROM sales WHERE occurred_at >= ? AND occurred_at <= ?",
            [$from, $nowUtc]
        );
        $done = (int) $sales['validated'] + (int) $sales['cancelled'];
        $methods = [];
        foreach ($this->db->fetchAllAssociative(
            "SELECT p.method, SUM(p.amount) AS amount FROM payments p JOIN sales s ON s.id = p.sale_id
              WHERE s.status = 'validated' AND s.occurred_at >= ? AND s.occurred_at <= ? GROUP BY p.method",
            [$from, $nowUtc]
        ) as $r) {
            $methods[$r['method']] = max(0, (int) $r['amount']);
        }
        $paidTotal = array_sum($methods);
        $paying = $this->db->fetchAllAssociative(
            'SELECT '.SubscriptionService::SQL_FEE." AS price_fcfa FROM shops s
              WHERE s.status <> 'suspended' AND ".SubscriptionService::sqlState('paid', SubscriptionService::today())
        );
        // Nouveaux payants : premier paiement (non annulé) dans la période.
        $newPaying = (int) $this->db->fetchOne(
            "SELECT COUNT(*) FROM (SELECT shop_id, MIN(created_at) AS first_paid FROM subscription_entries
              WHERE kind = 'payment' AND cancelled_at IS NULL GROUP BY shop_id) f WHERE f.first_paid >= ? AND f.first_paid <= ?",
            [$from, $nowUtc]
        );

        return [
            'period' => $period,
            'bounds' => $b,
            'active_shops' => $activeNow,
            'active_change' => null === $activePrev || 0 === $activePrev ? null : (int) round(($activeNow - $activePrev) * 100 / $activePrev),
            'new_shops' => (int) $this->db->fetchOne('SELECT COUNT(*) FROM shops WHERE created_at >= ? AND created_at <= ?', [$from, $nowUtc]),
            'paying' => \count($paying),
            'new_paying' => $newPaying,
            'mrr' => array_sum(array_map(fn ($r) => (int) $r['price_fcfa'], $paying)),
            'mrr_unpriced' => \count(array_filter($paying, fn ($r) => null === $r['price_fcfa'])),
            'cashed' => (int) $sales['cashed'],
            'cashed_mobile_money' => $methods['mobile_money'] ?? 0,
            'sales' => (int) $sales['validated'],
            'cancel_rate' => 0 === $done ? null : round((int) $sales['cancelled'] * 100 / $done, 1),
            'cancel_threshold' => (float) Rules::value($this->db, 'cancel_ratio_percent'),
            'methods' => [
                'cash' => $methods['cash'] ?? 0,
                'mobile_money' => $methods['mobile_money'] ?? 0,
                'credit' => $methods['credit'] ?? 0,
            ],
            'methods_total' => $paidTotal,
            'weeks' => $this->weeks(12, $now),
            'funnel' => $this->funnel($from, $nowUtc),
            'sync' => $this->sync($nowUtc),
            'todo' => $this->todo(),
        ];
    }

    private function activeShops(string $from, string $to): int
    {
        return (int) $this->db->fetchOne(
            "SELECT COUNT(DISTINCT shop_id) FROM sales WHERE status = 'validated' AND occurred_at >= ? AND occurred_at <= ?",
            [$from, $to]
        );
    }

    /** Inscriptions (commerces créés) et commerces actifs (au moins une vente) par semaine. */
    public function weeks(int $count, ?\DateTimeImmutable $now = null): array
    {
        $tz = new \DateTimeZone('Africa/Douala');
        $now = ($now ?? new \DateTimeImmutable('now'))->setTimezone($tz);
        $monday = $now->modify('monday this week')->setTime(0, 0);
        $start = $monday->modify(sprintf('-%d weeks', $count - 1));
        $utc = fn (\DateTimeImmutable $d) => $d->setTimezone(new \DateTimeZone('UTC'))->format('Y-m-d\TH:i:s.v\Z');
        $weeks = [];
        for ($i = 0; $i < $count; ++$i) {
            $w = $start->modify("+$i weeks");
            $weeks[] = ['label' => $w->format('d/m'), 'from' => $utc($w), 'to' => $utc($w->modify('+1 week')), 'signups' => 0, 'active' => 0];
        }
        $index = function (string $at) use ($weeks): ?int {
            foreach ($weeks as $i => $w) {
                if ($at >= $w['from'] && $at < $w['to']) {
                    return $i;
                }
            }

            return null;
        };
        foreach ($this->db->fetchFirstColumn('SELECT created_at FROM shops WHERE created_at >= ?', [$weeks[0]['from']]) as $at) {
            if (null !== $i = $index($at)) {
                ++$weeks[$i]['signups'];
            }
        }
        $seen = [];
        foreach ($this->db->fetchAllAssociative(
            "SELECT shop_id, occurred_at FROM sales WHERE status = 'validated' AND occurred_at >= ?",
            [$weeks[0]['from']]
        ) as $r) {
            if (null !== ($i = $index($r['occurred_at'])) && !isset($seen[$i][$r['shop_id']])) {
                $seen[$i][$r['shop_id']] = true;
                ++$weeks[$i]['active'];
            }
        }

        return array_map(fn ($w) => ['label' => $w['label'], 'signups' => $w['signups'], 'active' => $w['active']], $weeks);
    }

    /** Comptes de propriétaires créés sur la période, et jusqu'où ils sont allés. */
    private function funnel(string $from, string $to): array
    {
        $owners = "FROM users u WHERE u.created_at >= ? AND u.created_at <= ?
                     AND NOT EXISTS (SELECT 1 FROM memberships m WHERE m.user_id = u.id AND m.role <> 'owner')";
        $accounts = (int) $this->db->fetchOne("SELECT COUNT(*) $owners", [$from, $to]);
        $step = fn (string $cond, array $p = []) => (int) $this->db->fetchOne(
            "SELECT COUNT(*) $owners AND EXISTS (SELECT 1 FROM shops s WHERE s.owner_id = u.id AND $cond)", [$from, $to, ...$p]
        );
        $rows = [
            ['Comptes créés', $accounts],
            ['Commerce configuré', $step("s.status <> 'incomplete'")],
            ['Première vente', $step("EXISTS (SELECT 1 FROM sales v WHERE v.shop_id = s.id AND v.status = 'validated')")],
            ['Actifs à 30 jours', $step("EXISTS (SELECT 1 FROM sales v WHERE v.shop_id = s.id AND v.status = 'validated' AND v.occurred_at >= ?)",
                [gmdate('Y-m-d\TH:i:s.000\Z', time() - 30 * 86400)])],
        ];

        return array_map(fn ($r) => ['label' => $r[0], 'count' => $r[1], 'percent' => 0 === $accounts ? 0 : (int) round($r[1] * 100 / $accounts)], $rows);
    }

    private function sync(string $now): array
    {
        $limit = gmdate('Y-m-d\TH:i:s.000\Z', strtotime($now) - 3600 * Rules::value($this->db, 'stale_sync_hours'));
        $total = (int) $this->db->fetchOne("SELECT COUNT(*) FROM devices WHERE status = 'active' AND shop_id IS NOT NULL");
        $fresh = (int) $this->db->fetchOne("SELECT COUNT(*) FROM devices WHERE status = 'active' AND shop_id IS NOT NULL AND last_sync_at >= ?", [$limit]);

        return [
            'devices' => $total,
            'fresh_percent' => 0 === $total ? null : round($fresh * 100 / $total, 1),
            'stale' => $total - $fresh,
            'rejected_24h' => (int) $this->db->fetchOne("SELECT COUNT(*) FROM events WHERE status = 'rejected' AND received_at >= ?", [$limit]),
            'received_24h' => (int) $this->db->fetchOne('SELECT COUNT(*) FROM events WHERE received_at >= ?', [$limit]),
        ];
    }

    private function todo(): array
    {
        return [
            'alerts' => (int) $this->db->fetchOne("SELECT COUNT(*) FROM alerts WHERE status = 'open'"),
            'tickets' => (int) $this->db->fetchOne("SELECT COUNT(*) FROM support_tickets WHERE status = 'new'"),
            'no_legal_ids' => (int) $this->db->fetchOne("SELECT COUNT(*) FROM shops WHERE status = 'active' AND (rccm IS NULL OR rccm = '') AND (niu IS NULL OR niu = '')"),
        ];
    }

    public function setting(string $name): ?string
    {
        $v = $this->db->fetchOne('SELECT value FROM settings WHERE name = ?', [$name]);

        return false === $v ? null : (string) $v;
    }
}
