<?php

namespace App\Account;

use App\Billing\SubscriptionService;
use Doctrine\DBAL\Connection;

/** Réponse « Session » commune à l'inscription, la connexion et l'activation. */
final class Sessions
{
    public function __construct(private readonly Connection $db, private readonly SubscriptionService $subscriptions)
    {
    }

    public function describe(string $userId, string $token, string $deviceId): array
    {
        $user = $this->db->fetchAssociative('SELECT id, name, email, msisdn, locale FROM users WHERE id = ?', [$userId]);
        $memberships = $this->db->fetchAllAssociative(
            "SELECT m.id AS membership_id, m.shop_id, m.role, m.can_cancel_sales, s.name AS shop_name, s.status AS shop_status, s.plan_code
               FROM memberships m JOIN shops s ON s.id = m.shop_id
              WHERE m.user_id = ? AND m.status = 'active' ORDER BY m.created_at",
            [$userId]
        );
        $device = $this->db->fetchAssociative('SELECT id, shop_id, series_prefix, last_seq_received, last_hash FROM devices WHERE id = ?', [$deviceId]);

        return [
            'token' => $token,
            'user' => $user,
            'memberships' => array_map(fn (array $m): array => [
                'membership_id' => $m['membership_id'],
                'shop_id' => $m['shop_id'],
                'shop_name' => $m['shop_name'],
                'shop_status' => $m['shop_status'],
                'plan' => $m['plan_code'],
                'role' => $m['role'],
                'can_cancel_sales' => (bool) $m['can_cancel_sales'],
                'subscription' => $this->subscriptions->describe($m['shop_id'], 'owner' === $m['role']),
            ], $memberships),
            'device' => [
                'device_id' => $device['id'],
                'shop_id' => $device['shop_id'],
                'series_prefix' => $device['series_prefix'],
                'last_seq_received' => (int) $device['last_seq_received'],
                'last_hash' => $device['last_hash'],
            ],
        ];
    }
}
