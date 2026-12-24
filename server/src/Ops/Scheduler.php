<?php

namespace App\Ops;

use App\Billing\SubscriptionReminders;
use App\Support\Clock;
use App\Support\Rules;
use App\Sync\Alerts;
use Doctrine\DBAL\Connection;
use Doctrine\DBAL\Exception\UniqueConstraintViolationException;

/**
 * Tâches périodiques (T026). L'hébergement mutualisé n'a pas toujours de tâche cron : le passage se déclenche
 * par la tâche cron Camoo si elle existe (`bin/console kolo:cron` ou POST /deploy/cron), et sinon « au passage »
 * d'une synchro de téléphone. Au plus un passage par heure, quel que soit le nombre de déclencheurs.
 *
 * Il n'y a pas de file d'attente à vider (les e-mails partent tout de suite) ni d'agrégat à précalculer
 * (la vue d'ensemble se calcule à la demande) ; les tâches sont les rappels d'abonnement et les alertes no_sync.
 */
final class Scheduler
{
    public const INTERVAL_SECONDS = 3600;
    private const LAST_RUN = 'cron_last_run';

    public function __construct(
        private readonly Connection $db,
        private readonly SubscriptionReminders $reminders,
        private readonly Alerts $alerts,
    ) {
    }

    /** Lance un passage s'il est dû (ou toujours si $force). Renvoie le compte rendu, ou null si rien n'était dû. */
    public function tick(bool $force = false): ?array
    {
        if (!$this->claim($force)) {
            return null;
        }

        return [
            'reminders_sent' => $this->reminders->run(),
            'no_sync' => $this->noSync(),
        ];
    }

    /** Réserve le passage : un seul gagnant même si plusieurs synchros arrivent en même temps. */
    private function claim(bool $force): bool
    {
        $now = Clock::now();
        $due = Clock::inSeconds(-self::INTERVAL_SECONDS);
        try {
            $this->db->insert('settings', ['name' => self::LAST_RUN, 'value' => $now, 'updated_at' => $now]);

            return true;
        } catch (UniqueConstraintViolationException) {
        }
        $sql = 'UPDATE settings SET value = ?, updated_at = ? WHERE name = ?'.($force ? '' : ' AND value <= ?');
        $params = [$now, $now, self::LAST_RUN];
        if (!$force) {
            $params[] = $due;
        }

        return $this->db->executeStatement($sql, $params) > 0;
    }

    /**
     * Un téléphone actif qui ne s'est pas synchronisé depuis le délai réglé (« stale_sync_hours ») : une alerte
     * par téléphone, close dès qu'il se synchronise. Ses ventes ne sont pas perdues, elles attendent sur le téléphone.
     *
     * @return array{raised: int, closed: int}
     */
    private function noSync(): array
    {
        $hours = Rules::value($this->db, 'stale_sync_hours');
        $limit = Clock::inSeconds(-3600 * $hours);
        $raised = 0;
        $stale = $this->db->fetchAllAssociative(
            "SELECT d.id, d.shop_id, d.label, d.series_prefix FROM devices d JOIN shops s ON s.id = d.shop_id
              WHERE d.status = 'active' AND d.series_status = 'open' AND s.status <> 'suspended'
                AND d.last_sync_at IS NOT NULL AND d.last_sync_at < ?",
            [$limit]
        );
        foreach ($stale as $d) {
            if (false !== $this->alerts->openFor($d['shop_id'], 'no_sync', $d['id'])) {
                continue;
            }
            $this->alerts->raise($d['shop_id'], 'no_sync', sprintf(
                'Le téléphone « %s » (série %s) ne s’est pas synchronisé depuis plus de %d heures. Ses ventes sont gardées sur le téléphone : ouvrez Kolo avec Internet pour les envoyer.',
                $d['label'] ?: 'sans nom', $d['series_prefix'] ?? '—', $hours
            ), $d['id'], 'owner');
            ++$raised;
        }
        $closed = 0;
        $open = $this->db->fetchAllAssociative(
            "SELECT a.id, a.shop_id FROM alerts a JOIN devices d ON d.id = a.subject_ref
              WHERE a.type = 'no_sync' AND a.status = 'open' AND (d.last_sync_at >= ? OR d.series_status = 'closed' OR d.status <> 'active')",
            [$limit]
        );
        foreach ($open as $a) {
            $closed += $this->alerts->close($a['shop_id'], $a['id']) ? 1 : 0;
        }

        return ['raised' => $raised, 'closed' => $closed];
    }
}
