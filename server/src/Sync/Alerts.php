<?php

namespace App\Sync;

use App\Notification\NotificationChannel;
use App\Support\Clock;
use App\Support\Ids;
use Doctrine\DBAL\Connection;

/**
 * Alertes : constater, jamais accuser (constitution V). Une alerte est visible dans l'application
 * (redescendue par la synchro) et envoyée par e-mail au propriétaire et aux gérants qui ont un e-mail.
 */
final class Alerts
{
    public function __construct(
        private readonly Connection $db,
        private readonly ChangeLog $changes,
        private readonly NotificationChannel $notifier,
    ) {
    }

    /** Identifiant de l'alerte ouverte de ce type sur ce sujet, ou false. */
    public function openFor(string $shopId, string $type, string $subjectRef): string|false
    {
        return $this->db->fetchOne("SELECT id FROM alerts WHERE shop_id = ? AND type = ? AND subject_ref = ? AND status = 'open'", [$shopId, $type, $subjectRef]);
    }

    /** Clôt une alerte et la redescend aux téléphones. Sans effet si elle est déjà close. */
    public function close(string $shopId, string $alertId): bool
    {
        $done = $this->db->executeStatement(
            "UPDATE alerts SET status = 'closed', closed_at = ? WHERE id = ? AND shop_id = ? AND status = 'open'",
            [Clock::now(), $alertId, $shopId]
        );
        if ($done > 0) {
            $this->changes->snapshot($shopId, 'alert', 'alerts', $alertId);
        }

        return $done > 0;
    }

    public function raise(string $shopId, string $type, string $message, ?string $subjectRef = null, string $recipientRole = 'manager', bool $email = true): string
    {
        $id = Ids::new();
        $row = [
            'id' => $id,
            'shop_id' => $shopId,
            'type' => $type,
            'subject_ref' => $subjectRef,
            'message' => mb_substr($message, 0, 500),
            'recipient_role' => $recipientRole,
            'status' => 'open',
            'raised_at' => Clock::now(),
        ];
        $this->db->insert('alerts', $row);
        $this->changes->record($shopId, 'alert', $id, $row);

        if ($email) {
            $shop = $this->db->fetchAssociative('SELECT name, locale FROM shops WHERE id = ?', [$shopId]);
            $roles = 'owner' === $recipientRole ? ['owner'] : ['owner', 'manager'];
            $recipients = $this->db->fetchAllAssociative(
                sprintf("SELECT u.email, u.locale FROM memberships m JOIN users u ON u.id = m.user_id
                  WHERE m.shop_id = ? AND m.status = 'active' AND u.email IS NOT NULL AND m.role IN ('%s')", implode("','", $roles)),
                [$shopId]
            );
            foreach ($recipients as $r) {
                $this->notifier->send($r['email'], 'alert', ['shop_name' => $shop['name'] ?? '', 'message' => $message], $r['locale'] ?? 'fr', $shopId);
            }
        }

        return $id;
    }
}
