<?php

namespace App\Billing;

use App\Support\Clock;
use Doctrine\DBAL\Connection;
use Doctrine\DBAL\Exception\UniqueConstraintViolationException;

/**
 * Rappels d'échéance à J-7, J-1 et J0, une seule fois par étape et par échéance.
 * L'hébergement n'a pas de tâche planifiée : ils partent « au passage », à chaque synchro
 * d'un téléphone du commerce et à l'ouverture de la page « Abonnements » du back-office.
 */
final class SubscriptionReminders
{
    /** Avant l'échéance. */
    public const STEPS = ['d7' => 7, 'd1' => 1, 'd0' => 0];

    /** Avant le blocage effectif, quand un délai de grâce existe. */
    public const CUTOFF_STEPS = ['c7' => 7, 'c1' => 1];

    public function __construct(private readonly Connection $db, private readonly SubscriptionService $subscriptions)
    {
    }

    /** Envoie les rappels dus (d'un commerce, ou de tous). Renvoie le nombre d'e-mails tentés. */
    public function run(?string $shopId = null): int
    {
        return $this->send('access_until', self::STEPS, $shopId, false)
            + $this->send('blocked_after', self::CUTOFF_STEPS, $shopId, true);
    }

    private function send(string $column, array $steps, ?string $shopId, bool $cutoff): int
    {
        $today = SubscriptionService::today();
        $dates = [];
        foreach ($steps as $step => $days) {
            $dates[SubscriptionService::addDays($today, $days)] = $step;
        }
        $in = implode(',', array_fill(0, count($dates), '?'));
        $sql = "SELECT * FROM shops WHERE status <> 'suspended' AND $column IN ($in)".($cutoff ? ' AND blocked_after > access_until' : '');
        $params = array_keys($dates);
        if (null !== $shopId) {
            $sql .= ' AND id = ?';
            $params[] = $shopId;
        }
        $sent = 0;
        foreach ($this->db->fetchAllAssociative($sql, $params) as $shop) {
            $step = $dates[$shop[$column]];
            try {
                $this->db->insert('subscription_reminders', ['shop_id' => $shop['id'], 'due_date' => $shop[$column], 'step' => $step, 'sent_at' => Clock::now()]);
            } catch (UniqueConstraintViolationException) {
                continue; // déjà envoyé
            }
            $this->subscriptions->mailOwner($shop['id'], 'subscription_reminder', [
                'days_left' => $steps[$step], 'due_date' => $shop[$column], 'cutoff' => $cutoff, 'access_until' => $shop['access_until'],
                'trial' => 'trial' === $this->subscriptions->state($shop),
                'fee' => $this->subscriptions->fee($shop),
                'size_name' => $this->db->fetchOne('SELECT name FROM plans WHERE code = ?', [$shop['plan_code']]) ?: '',
            ]);
            ++$sent;
        }

        return $sent;
    }
}
