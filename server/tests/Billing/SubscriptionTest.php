<?php

namespace App\Tests\Billing;

use App\Billing\SubscriptionReminders;
use App\Billing\SubscriptionService;
use App\Tests\KoloTestCase;

/** Spec 002 : essai de 3 mois, paiement, prolongation, annulation, rappels, état vu par le téléphone. */
final class SubscriptionTest extends KoloTestCase
{
    private function service(): SubscriptionService
    {
        return static::getContainer()->get(SubscriptionService::class);
    }

    private function until(string $shop): string
    {
        return (string) $this->db->fetchOne('SELECT access_until FROM shops WHERE id = ?', [$shop]);
    }

    public function testNewShopGetsANinetyDayTrialVisibleInTheSessionAndPull(): void
    {
        [$token, , , $shop] = $this->owner();
        $end = SubscriptionService::addDays(SubscriptionService::today(), 90);
        self::assertSame($end, $this->until($shop));
        self::assertSame($end, $this->db->fetchOne('SELECT trial_ends_at FROM shops'));
        self::assertSame('petite', $this->db->fetchOne('SELECT plan_code FROM shops'));

        $me = $this->json('GET', '/api/v1/me', [], $token);
        $sub = $me['memberships'][0]['subscription'];
        self::assertSame('trial', $sub['state']);
        self::assertSame($end, $sub['access_until']);
        self::assertSame(3000, $sub['monthly_fee_fcfa']);
        self::assertSame([], $sub['payments'], 'le propriétaire voit son historique');

        $pull = $this->json('GET', '/api/v1/sync/pull?cursor=0', [], $token);
        $shopRow = array_values(array_filter($pull['changes'], fn ($c) => 'shop' === $c['entity']))[0]['data'];
        self::assertSame($end, $shopRow['access_until'], 'l’échéance redescend au téléphone');
    }

    public function testTrialDurationFollowsTheRule(): void
    {
        $this->db->insert('settings', ['name' => 'trial_days', 'value' => '30', 'updated_at' => gmdate('c')]);
        [, , , $shop] = $this->owner();
        self::assertSame(SubscriptionService::addDays(SubscriptionService::today(), 30), $this->until($shop));
    }

    public function testPaymentAddsToTheCurrentPeriodOrStartsTodayWhenExpired(): void
    {
        [, , , $shop] = $this->owner();
        $s = $this->service();
        $trialEnd = $this->until($shop);
        $entry = $s->recordPayment($shop, 1, 3000, 'trugroup_money', 'SG-42', 'agent');
        self::assertSame(SubscriptionService::addDays($trialEnd, 1), $entry['period_start'], 'payé d’avance : aucun jour perdu');
        $expected = (new \DateTimeImmutable($entry['period_start']))->modify('+1 month')->modify('-1 day')->format('Y-m-d');
        self::assertSame($expected, $this->until($shop));
        self::assertSame('paid', $s->state($s->shop($shop)));
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM outgoing_mails WHERE template = 'subscription_receipt'"), 'reçu envoyé');

        // Échu depuis longtemps : la période payée part d'aujourd'hui.
        $this->db->update('shops', ['trial_ends_at' => '2026-01-01'], ['id' => $shop]);
        $this->db->delete('subscription_entries', ['shop_id' => $shop]);
        $s->recompute($shop);
        self::assertSame('unpaid', $s->state($s->shop($shop)));
        $entry = $s->recordPayment($shop, 3, 9000, 'cash', '', 'agent');
        self::assertSame(SubscriptionService::today(), $entry['period_start']);
        self::assertSame('paid', $s->state($s->shop($shop)), 'accès rétabli tout de suite');
    }

    public function testCancellingAPaymentRecomputesWithoutDeletingIt(): void
    {
        [, , , $shop] = $this->owner();
        $s = $this->service();
        $trialEnd = $this->until($shop);
        $first = $s->recordPayment($shop, 1, 3000, 'cash', '', 'agent');
        $s->recordPayment($shop, 1, 3000, 'cash', '', 'agent');
        $s->cancel($shop, $first['id'], 'Saisi deux fois', 'agent');
        $expected = (new \DateTimeImmutable(SubscriptionService::addDays($trialEnd, 1)))->modify('+1 month')->modify('-1 day')->format('Y-m-d');
        self::assertSame($expected, $this->until($shop), 'un seul mois compte');
        self::assertSame(2, (int) $this->db->fetchOne('SELECT COUNT(*) FROM subscription_entries'));
        $this->expectException(\InvalidArgumentException::class);
        $s->cancel($shop, $first['id'], 'Encore', 'agent');
    }

    public function testInvalidPaymentsAreRefused(): void
    {
        [, , , $shop] = $this->owner();
        foreach ([[2, 'cash', ''], [1, 'bitcoin', ''], [1, 'trugroup_money', '']] as [$months, $method, $ref]) {
            try {
                $this->service()->recordPayment($shop, $months, 3000, $method, $ref, 'agent');
                self::fail("$months / $method aurait dû être refusé");
            } catch (\InvalidArgumentException) {
            }
        }
        self::assertSame(0, (int) $this->db->fetchOne('SELECT COUNT(*) FROM subscription_entries'));
    }

    public function testRemindersGoOutOncePerStep(): void
    {
        [$token, , , $shop] = $this->owner();
        $this->db->update('shops', ['trial_ends_at' => SubscriptionService::addDays(SubscriptionService::today(), 7)], ['id' => $shop]);
        $this->service()->recompute($shop);
        $this->json('GET', '/api/v1/sync/pull?cursor=0', [], $token);
        $this->json('GET', '/api/v1/sync/pull?cursor=0', [], $token);
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM outgoing_mails WHERE template = 'subscription_reminder'"), 'une seule fois');
        self::assertSame(0, static::getContainer()->get(SubscriptionReminders::class)->run());

        $this->db->update('shops', ['trial_ends_at' => SubscriptionService::today()], ['id' => $shop]);
        $this->service()->recompute($shop);
        self::assertSame(1, static::getContainer()->get(SubscriptionReminders::class)->run(), 'J0 est une autre étape');
    }

    public function testUnpaidShopStillSyncsAndReadsItsSubscription(): void
    {
        [$token, , , $shop] = $this->owner();
        $this->db->update('shops', ['trial_ends_at' => '2026-01-01'], ['id' => $shop]);
        $this->service()->recompute($shop);
        $sub = $this->json('GET', '/api/v1/subscription', [], $token);
        self::assertSame(200, $this->status());
        self::assertSame('unpaid', $sub['state']);
        self::assertSame('2026-01-01', $sub['access_until']);
        $this->json('GET', '/api/v1/sync/pull?cursor=0', [], $token);
        self::assertSame(200, $this->status(), 'un impayé synchronise toujours : rien n’est perdu');
    }

    public function testBackfillGivesExistingShopsATrialFromToday(): void
    {
        [, , , $shop] = $this->owner();
        $this->db->update('shops', ['trial_ends_at' => null, 'access_until' => null], ['id' => $shop]);
        self::assertSame(1, $this->service()->backfill());
        self::assertSame(SubscriptionService::addDays(SubscriptionService::today(), 90), $this->until($shop));
        self::assertSame(0, $this->service()->backfill());
    }

    public function testGracePeriodKeepsSellingThenBlocks(): void
    {
        [$token, , , $shop] = $this->owner();
        $s = $this->service();
        $yesterday = SubscriptionService::addDays(SubscriptionService::today(), -1);
        $this->db->update('shops', ['trial_ends_at' => $yesterday], ['id' => $shop]);
        $s->recompute($shop);
        self::assertSame(SubscriptionService::addDays($yesterday, 90), $this->db->fetchOne('SELECT blocked_after FROM shops'), 'délai de grâce de 90 jours par défaut');
        self::assertSame('late', $s->state($s->shop($shop)));
        $sub = $this->json('GET', '/api/v1/subscription', [], $token);
        self::assertSame('late', $sub['state']);
        self::assertSame(90, $sub['grace_days']);

        $this->db->insert('settings', ['name' => 'grace_days', 'value' => '0', 'updated_at' => gmdate('c')]);
        self::assertSame(1, $s->refreshGrace());
        self::assertSame('unpaid', $s->state($s->shop($shop)), 'sans délai de grâce : bloqué dès le lendemain');
    }

    public function testCutoffRemindersOnlyWithAGracePeriod(): void
    {
        [, , , $shop] = $this->owner();
        $s = $this->service();
        // Échéance passée, blocage dans 7 jours.
        $this->db->update('shops', ['trial_ends_at' => SubscriptionService::addDays(SubscriptionService::today(), -83)], ['id' => $shop]);
        $s->recompute($shop);
        self::assertSame(SubscriptionService::addDays(SubscriptionService::today(), 7), $this->db->fetchOne('SELECT blocked_after FROM shops'));
        self::assertSame(1, static::getContainer()->get(SubscriptionReminders::class)->run());
        self::assertSame('c7', $this->db->fetchOne('SELECT step FROM subscription_reminders'));
        self::assertSame(0, static::getContainer()->get(SubscriptionReminders::class)->run());
    }
}
