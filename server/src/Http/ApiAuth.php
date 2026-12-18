<?php

namespace App\Http;

use App\Support\Clock;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\Request;

/**
 * Authentification par jeton d'appareil (« Authorization: Bearer … »).
 * Seule l'empreinte SHA-256 du jeton est stockée. Un appareil suspendu, un utilisateur
 * désactivé ou une appartenance désactivée sont refusés (FR-005, US7 scénario 8).
 */
final class ApiAuth
{
    public function __construct(private readonly Connection $db)
    {
    }

    public static function newToken(): string
    {
        return bin2hex(random_bytes(32));
    }

    public function issue(string $userId, string $deviceId): string
    {
        $token = self::newToken();
        $this->db->insert('api_tokens', [
            'token_hash' => hash('sha256', $token),
            'user_id' => $userId,
            'device_id' => $deviceId,
            'created_at' => Clock::now(),
        ]);

        return $token;
    }

    public function require(Request $request): AuthContext
    {
        $header = (string) $request->headers->get('Authorization', '');
        if (!preg_match('/^Bearer\s+([a-f0-9]{64})$/', $header, $m)) {
            throw new ApiException(401, 'unauthenticated', 'Connexion requise.');
        }
        $row = $this->db->fetchAssociative(
            'SELECT t.user_id, t.device_id, d.shop_id, d.status AS device_status, u.status AS user_status
               FROM api_tokens t
               JOIN devices d ON d.id = t.device_id
               JOIN users u ON u.id = t.user_id
              WHERE t.token_hash = ? AND t.revoked_at IS NULL',
            [hash('sha256', $m[1])]
        );
        if (false === $row) {
            throw new ApiException(401, 'unauthenticated', 'Session expirée, reconnectez-vous.');
        }
        if ('active' !== $row['user_status']) {
            throw new ApiException(403, 'user_disabled', 'Votre accès a été désactivé par le propriétaire.');
        }
        if ('active' !== $row['device_status']) {
            throw new ApiException(403, 'device_suspended', 'Ce téléphone est suspendu. Contactez le propriétaire.');
        }

        $role = null;
        if (null !== $row['shop_id']) {
            $membership = $this->db->fetchAssociative(
                'SELECT role, status FROM memberships WHERE user_id = ? AND shop_id = ?',
                [$row['user_id'], $row['shop_id']]
            );
            if (false !== $membership && 'active' !== $membership['status']) {
                throw new ApiException(403, 'user_disabled', 'Votre accès a été désactivé par le propriétaire.');
            }
            $role = false === $membership ? null : $membership['role'];
            // Suspendu par TRU GROUP (back-office) : rien n'est perdu, tout reste sur le téléphone
            // et repart à la réactivation.
            if ('suspended' === $this->db->fetchOne('SELECT status FROM shops WHERE id = ?', [$row['shop_id']])) {
                throw new ApiException(403, 'shop_suspended', 'Ce commerce est suspendu. Vos données restent sur le téléphone. Contactez TRU GROUP : tru.partners@trugroup.cm.');
            }
        }

        return new AuthContext($row['user_id'], $row['device_id'], $row['shop_id'], $role);
    }
}
