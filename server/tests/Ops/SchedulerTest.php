<?php

namespace App\Tests\Ops;

use App\Ops\Scheduler;
use App\Support\Clock;
use App\Support\Ids;
use App\Tests\KoloTestCase;

/** Tâches périodiques (T026) : au plus un passage par heure, alertes de téléphone sans synchro. */
final class SchedulerTest extends KoloTestCase
{
    public function testNoSyncAlertIsRaisedOnceThenClosedWhenThePhoneSyncs(): void
    {
        [$token, $owner, $device, $shop] = $this->owner();
        $session = Ids::new();
        $this->push($token, $device, [$this->event($device, $shop, $owner, 'cash_session.opened', ['session_id' => $session, 'opening_float' => 0], $session)]);
        $scheduler = static::getContainer()->get(Scheduler::class);

        self::assertSame(['raised' => 0, 'closed' => 0], $scheduler->tick(true)['no_sync'], 'téléphone à jour');
        self::assertNull($scheduler->tick(), 'au plus un passage par heure');

        $this->db->update('devices', ['last_sync_at' => Clock::inSeconds(-25 * 3600)], ['id' => $device]);
        self::assertSame(['raised' => 1, 'closed' => 0], $scheduler->tick(true)['no_sync']);
        $alert = $this->db->fetchAssociative("SELECT * FROM alerts WHERE type = 'no_sync'");
        self::assertSame($device, $alert['subject_ref']);
        self::assertSame('owner', $alert['recipient_role']);
        self::assertStringContainsString('série C01', $alert['message']);
        self::assertStringContainsString('gardées sur le téléphone', $alert['message'], 'constater, jamais accuser');
        self::assertSame(['raised' => 0, 'closed' => 0], $scheduler->tick(true)['no_sync'], 'une seule alerte ouverte par téléphone');

        // La synchro suivante déclenche aussi le passage « au passage » si l'heure est écoulée.
        $this->db->update('settings', ['value' => Clock::inSeconds(-2 * 3600)], ['name' => 'cron_last_run']);
        $this->json('GET', '/api/v1/sync/pull', [], $token);
        self::assertSame(200, $this->status());
        self::assertSame('closed', $this->db->fetchOne('SELECT status FROM alerts WHERE id = ?', [$alert['id']]));
        self::assertGreaterThan(Clock::inSeconds(-60), $this->db->fetchOne("SELECT value FROM settings WHERE name = 'cron_last_run'"));
    }

    public function testCronRouteNeedsTheDeployToken(): void
    {
        $this->json('POST', '/deploy/cron');
        self::assertSame(404, $this->status());
        $ok = $this->json('POST', '/deploy/cron?force=1', [], null, ['X-Deploy-Token' => $_ENV['DEPLOY_TOKEN'] ?? $_SERVER['DEPLOY_TOKEN']]);
        self::assertSame('ok', $ok['status']);
        self::assertArrayHasKey('reminders_sent', $ok);
        $again = $this->json('POST', '/deploy/cron', [], null, ['X-Deploy-Token' => $_ENV['DEPLOY_TOKEN'] ?? $_SERVER['DEPLOY_TOKEN']]);
        self::assertSame('skipped', $again['status']);
    }
}
