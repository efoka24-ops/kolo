<?php

namespace App\Admin;

use App\Notification\NotificationChannel;
use App\Support\Clock;
use App\Support\Ids;
use Doctrine\DBAL\Connection;

/**
 * Un agent n'a jamais de mot de passe envoyé par e-mail : il reçoit un lien valable 48 heures,
 * choisit son mot de passe et associe son application d'authentification (code à 6 chiffres).
 */
final class AdminInvitations
{
    public const TTL_SECONDS = 172800;

    public function __construct(
        private readonly Connection $db,
        private readonly NotificationChannel $notifier,
        private readonly string $publicUrl,
    ) {
    }

    /** Invite (ou ré-invite) un agent. Renvoie le lien, aussi envoyé par e-mail. */
    public function invite(string $email, string $name, string $role, ?string $invitedBy): string
    {
        $email = mb_strtolower(trim($email));
        if (!filter_var($email, FILTER_VALIDATE_EMAIL)) {
            throw new \InvalidArgumentException('Adresse e-mail invalide.');
        }
        if (!isset(AdminAuth::ROLES[$role])) {
            throw new \InvalidArgumentException('Rôle inconnu.');
        }
        $name = trim($name);
        if ('' === $name || mb_strlen($name) > 120) {
            throw new \InvalidArgumentException('Indiquez le nom de l’agent.');
        }
        $existing = $this->db->fetchAssociative('SELECT id, status FROM admin_users WHERE email = ?', [$email]);
        if (false !== $existing && 'invited' !== $existing['status']) {
            throw new \InvalidArgumentException('Cet agent a déjà un compte.');
        }
        $id = false !== $existing ? $existing['id'] : Ids::new();
        if (false === $existing) {
            $this->db->insert('admin_users', ['id' => $id, 'email' => $email, 'name' => $name, 'role' => $role, 'status' => 'invited', 'created_at' => Clock::now()]);
        } else {
            $this->db->update('admin_users', ['name' => $name, 'role' => $role, 'updated_at' => Clock::now()], ['id' => $id]);
            $this->db->delete('admin_invitations', ['admin_id' => $id]);
        }
        $token = rtrim(strtr(base64_encode(random_bytes(32)), '+/', '-_'), '=');
        $this->db->insert('admin_invitations', ['token_hash' => hash('sha256', $token), 'admin_id' => $id, 'expires_at' => Clock::inSeconds(self::TTL_SECONDS)]);
        $link = rtrim($this->publicUrl, '/').'/admin/invitation/'.$token;
        $this->notifier->send($email, 'admin_invite', ['name' => $name, 'role_label' => AdminAuth::ROLES[$role], 'link' => $link]);

        return $link;
    }

    /** L'agent invité correspondant à un lien encore valable, ou null. */
    public function find(string $token): ?array
    {
        $row = $this->db->fetchAssociative(
            'SELECT a.*, i.token_hash FROM admin_invitations i JOIN admin_users a ON a.id = i.admin_id
              WHERE i.token_hash = ? AND i.used_at IS NULL AND i.expires_at > ? AND a.status = ?',
            [hash('sha256', $token), Clock::now(), 'invited']
        );

        return false === $row ? null : $row;
    }

    public function complete(string $token, string $passwordHash, string $totpSecret, int $step): void
    {
        $invite = $this->find($token) ?? throw new \InvalidArgumentException('Lien expiré.');
        $this->db->transactional(function () use ($invite, $passwordHash, $totpSecret, $step) {
            $this->db->update('admin_users', [
                'password_hash' => $passwordHash, 'totp_secret' => $totpSecret, 'totp_last_step' => $step,
                'status' => 'active', 'last_login_at' => Clock::now(), 'updated_at' => Clock::now(),
            ], ['id' => $invite['id']]);
            $this->db->update('admin_invitations', ['used_at' => Clock::now()], ['token_hash' => $invite['token_hash']]);
        });
    }
}
