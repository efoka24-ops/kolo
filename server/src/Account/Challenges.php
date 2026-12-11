<?php

namespace App\Account;

use App\Http\ApiException;
use App\Support\Clock;
use App\Support\Ids;
use Doctrine\DBAL\Connection;

/**
 * Codes de confirmation affichés à l'écran (décision du 2026-12-10) : le code est renvoyé dans la réponse,
 * jamais envoyé. Il lie la confirmation à la demande (usage unique, 5 min) ; seule son empreinte est stockée.
 */
final class Challenges
{
    public const TTL_S = 300;
    public const ACTIVATION_TTL_S = 900;
    public const MAX_PER_HOUR = 5;
    public const MAX_ATTEMPTS = 5;

    private ?string $failedId = null;

    public function __construct(private readonly Connection $db)
    {
    }

    /**
     * Compte l'essai raté. À appeler APRÈS l'annulation de la transaction de l'appelant :
     * écrit dedans, le compteur serait annulé lui aussi et un code pourrait être deviné sans limite.
     */
    public function recordFailure(): void
    {
        if (null !== $this->failedId) {
            $this->db->executeStatement('UPDATE confirmation_codes SET attempts = attempts + 1 WHERE id = ?', [$this->failedId]);
            $this->failedId = null;
        }
    }

    /** Code d'activation d'un membre ; les codes précédents de cette personne ne valent plus rien. */
    public function createActivation(string $userId): array
    {
        $this->db->executeStatement("UPDATE confirmation_codes SET used_at = ? WHERE user_id = ? AND purpose = 'activation' AND used_at IS NULL", [Clock::now(), $userId]);

        return $this->create('activation', null, $userId, null, null, self::ACTIVATION_TTL_S);
    }

    public function rateLimit(?string $deviceId, ?string $ipHash): void
    {
        $since = Clock::inSeconds(-3600);
        foreach (['device_id' => $deviceId, 'ip_hash' => $ipHash] as $col => $value) {
            if (null === $value) {
                continue;
            }
            $n = (int) $this->db->fetchOne(sprintf('SELECT COUNT(*) FROM confirmation_codes WHERE %s = ? AND created_at > ?', $col), [$value, $since]);
            if ($n >= self::MAX_PER_HOUR) {
                throw new ApiException(429, 'too_many_codes', 'Trop de demandes de code. Réessayez dans une heure.');
            }
        }
    }

    /** @return array{challenge_id: string, code: string, expires_in_s: int} */
    public function create(string $purpose, ?string $email, ?string $userId, ?string $deviceId, ?string $ipHash, int $ttl = self::TTL_S): array
    {
        $id = Ids::new();
        $code = sprintf('%06d', random_int(0, 999_999));
        $this->db->insert('confirmation_codes', [
            'id' => $id,
            'email_hash' => null === $email ? null : Ids::hashPersonal($email),
            'user_id' => $userId,
            'code_hash' => self::hash($id, $code),
            'purpose' => $purpose,
            'channel' => 'screen',
            'device_id' => $deviceId,
            'ip_hash' => $ipHash,
            'expires_at' => Clock::inSeconds($ttl),
            'created_at' => Clock::now(),
        ]);

        return ['challenge_id' => $id, 'code' => $code, 'expires_in_s' => $ttl];
    }

    /** Vérifie et consomme un code. */
    public function consume(?string $challengeId, mixed $code, string $purpose, ?string $email = null): array
    {
        if (!is_string($code) || !preg_match('/^\d{6}$/', $code)) {
            throw new ApiException(422, 'code_invalid', 'Code incorrect.', 'code');
        }
        $row = null === $challengeId ? false : $this->db->fetchAssociative('SELECT * FROM confirmation_codes WHERE id = ? AND purpose = ?', [$challengeId, $purpose]);
        $this->check($row, $code, $email);

        return $row;
    }

    /** Code d'activation d'un membre : retrouvé par utilisateur, sans identifiant de demande. */
    public function consumeActivation(string $userId, mixed $code): array
    {
        if (!is_string($code) || !preg_match('/^\d{6}$/', $code)) {
            throw new ApiException(422, 'code_invalid', 'Code incorrect.', 'code');
        }
        $row = $this->db->fetchAssociative(
            "SELECT * FROM confirmation_codes WHERE user_id = ? AND purpose = 'activation' AND used_at IS NULL ORDER BY created_at DESC LIMIT 1",
            [$userId]
        );
        $this->check($row, $code, null);

        return $row;
    }

    private function check(array|false $row, string $code, ?string $email): void
    {
        if (false === $row || null !== $row['used_at']) {
            throw new ApiException(422, 'code_invalid', 'Code déjà utilisé ou inconnu. Demandez-en un nouveau.', 'code');
        }
        if ($row['expires_at'] < Clock::now()) {
            throw new ApiException(422, 'code_expired', 'Code expiré. Demandez-en un nouveau.', 'code');
        }
        if ((int) $row['attempts'] >= self::MAX_ATTEMPTS) {
            throw new ApiException(422, 'code_locked', 'Trop d\'essais. Demandez un nouveau code.', 'code');
        }
        $ok = hash_equals($row['code_hash'], self::hash($row['id'], $code))
            && (null === $email || hash_equals((string) $row['email_hash'], Ids::hashPersonal($email)));
        if (!$ok) {
            $this->failedId = $row['id'];
            throw new ApiException(422, 'code_invalid', 'Code incorrect.', 'code');
        }
        $this->db->update('confirmation_codes', ['used_at' => Clock::now()], ['id' => $row['id']]);
    }

    private static function hash(string $id, string $code): string
    {
        return hash('sha256', $id.'|'.$code);
    }
}
