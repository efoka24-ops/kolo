<?php

namespace App\Controller\Api;

use App\Account\Challenges;
use App\Account\Devices;
use App\Account\Sessions;
use App\Http\ApiAuth;
use App\Http\ApiException;
use App\Http\Json;
use App\Notification\NotificationChannel;
use App\Support\Clock;
use App\Support\Ids;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\JsonResponse;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\Routing\Attribute\Route;

/** Inscription, connexion, activation et mot de passe oublié (US1, US7, FR-001 à FR-006). */
#[Route('/api/v1/auth')]
final class AuthController
{
    public function __construct(
        private readonly Connection $db,
        private readonly Challenges $challenges,
        private readonly Devices $devices,
        private readonly Sessions $sessions,
        private readonly ApiAuth $auth,
        private readonly NotificationChannel $notifier,
        private readonly string $publicUrl,
    ) {
    }

    #[Route('/code', methods: ['POST'])]
    public function code(Request $request): JsonResponse
    {
        $body = Json::body($request);
        $purpose = Json::oneOf($body, 'purpose', ['signup', 'new_device']);
        $email = Json::email($body);
        $deviceId = strtolower((string) Json::uuid($body, 'device_id'));
        $ipHash = self::ipHash($request);
        $this->challenges->rateLimit($deviceId, $ipHash);

        if ('signup' === $purpose) {
            $msisdn = Json::msisdn($body);
            if (false !== $this->db->fetchOne('SELECT 1 FROM users WHERE email = ?', [$email])) {
                throw new ApiException(409, 'email_taken', 'Cette adresse e-mail a déjà un compte. Connectez-vous.', 'email');
            }
            if (false !== $this->db->fetchOne('SELECT 1 FROM users WHERE msisdn = ?', [$msisdn])) {
                throw new ApiException(409, 'msisdn_taken', 'Ce numéro a déjà un compte. Connectez-vous.', 'msisdn');
            }
        }

        return new JsonResponse($this->challenges->create($purpose, $email, null, $deviceId, $ipHash), 201);
    }

    #[Route('/signup', methods: ['POST'])]
    public function signup(Request $request): JsonResponse
    {
        $body = Json::body($request);
        $name = Json::str($body, 'name', 120);
        $email = Json::email($body);
        $msisdn = Json::msisdn($body);
        $password = self::password($body);
        $device = Devices::readInfo($body);

        $this->db->beginTransaction();
        try {
            $this->challenges->consume(Json::uuid($body, 'challenge_id'), $body['code'] ?? null, 'signup', $email);
            if (false !== $this->db->fetchOne('SELECT 1 FROM users WHERE email = ? OR msisdn = ?', [$email, $msisdn])) {
                throw new ApiException(409, 'account_exists', 'Un compte existe déjà avec cet e-mail ou ce numéro.');
            }
            $userId = Ids::new();
            $this->db->insert('users', [
                'id' => $userId,
                'email' => $email,
                'msisdn' => $msisdn,
                'name' => $name,
                'password_hash' => password_hash($password, PASSWORD_DEFAULT),
                'status' => 'active',
                'locale' => self::locale($request),
                'created_at' => Clock::now(),
            ]);
            $this->devices->enroll($userId, $device, null);
            $token = $this->auth->issue($userId, $device['device_id']);
            $this->db->commit();
        } catch (\Throwable $t) {
            $this->db->rollBack();
            $this->challenges->recordFailure();
            throw $t;
        }
        $this->notifier->send($email, 'signup_confirmed', ['name' => $name, 'public_url' => $this->publicUrl], self::locale($request));

        return new JsonResponse($this->sessions->describe($userId, $token, $device['device_id']), 201);
    }

    #[Route('/login', methods: ['POST'])]
    public function login(Request $request): JsonResponse
    {
        $body = Json::body($request);
        $email = Json::email($body);
        $password = (string) ($body['password'] ?? '');
        $device = Devices::readInfo($body);

        $user = $this->db->fetchAssociative('SELECT * FROM users WHERE email = ?', [$email]);
        $hash = false === $user ? '$2y$10$abcdefghijklmnopqrstuuJtS5HcVEqQ6eGq7rLQm1Hk4W3f8l9Iu' : (string) $user['password_hash'];
        if (!password_verify($password, $hash) || false === $user) {
            throw new ApiException(401, 'bad_credentials', 'E-mail ou mot de passe incorrect.');
        }
        if ('active' !== $user['status']) {
            throw new ApiException(403, 'user_disabled', 'Ce compte est désactivé.');
        }

        $this->db->beginTransaction();
        try {
            $this->challenges->consume(Json::uuid($body, 'challenge_id'), $body['code'] ?? null, 'new_device', $email);
            $shopId = $this->db->fetchOne("SELECT shop_id FROM memberships WHERE user_id = ? AND status = 'active' ORDER BY created_at LIMIT 1", [$user['id']]);
            $this->devices->enroll($user['id'], $device, false === $shopId ? null : $shopId);
            $token = $this->auth->issue($user['id'], $device['device_id']);
            $this->db->commit();
        } catch (\Throwable $t) {
            $this->db->rollBack();
            $this->challenges->recordFailure();
            throw $t;
        }

        return new JsonResponse($this->sessions->describe($user['id'], $token, $device['device_id']));
    }

    /** Gérant ou caissier : code d'activation donné sur place par le propriétaire (FR-005, FR-006). */
    #[Route('/activate', methods: ['POST'])]
    public function activate(Request $request): JsonResponse
    {
        $body = Json::body($request);
        $msisdn = Json::msisdn($body);
        $device = Devices::readInfo($body);
        $this->challenges->rateLimit($device['device_id'], null);

        $user = $this->db->fetchAssociative('SELECT * FROM users WHERE msisdn = ?', [$msisdn]);
        if (false === $user) {
            throw new ApiException(422, 'code_invalid', 'Code incorrect.', 'code');
        }
        $this->db->beginTransaction();
        try {
            $this->challenges->consumeActivation($user['id'], $body['code'] ?? null);
            $shopId = $this->db->fetchOne("SELECT shop_id FROM memberships WHERE user_id = ? AND status = 'active' ORDER BY created_at LIMIT 1", [$user['id']]);
            if (false === $shopId) {
                throw new ApiException(403, 'user_disabled', 'Votre accès a été désactivé par le propriétaire.');
            }
            $this->devices->enroll($user['id'], $device, $shopId);
            $token = $this->auth->issue($user['id'], $device['device_id']);
            $this->db->commit();
        } catch (\Throwable $t) {
            $this->db->rollBack();
            $this->challenges->recordFailure();
            throw $t;
        }

        return new JsonResponse($this->sessions->describe($user['id'], $token, $device['device_id']));
    }

    /** Seule exception à l'affichage à l'écran : un lien est envoyé à l'e-mail du compte. */
    #[Route('/password-reset', methods: ['POST'])]
    public function passwordReset(Request $request): JsonResponse
    {
        $email = Json::email(Json::body($request));
        $user = $this->db->fetchAssociative("SELECT id, name, locale FROM users WHERE email = ? AND status = 'active'", [$email]);
        if (false !== $user) {
            $recent = (int) $this->db->fetchOne('SELECT COUNT(*) FROM password_resets WHERE user_id = ? AND created_at > ?', [$user['id'], Clock::inSeconds(-3600)]);
            if ($recent < 3) {
                $token = bin2hex(random_bytes(32));
                $this->db->insert('password_resets', [
                    'id' => Ids::new(),
                    'user_id' => $user['id'],
                    'token_hash' => hash('sha256', $token),
                    'expires_at' => Clock::inSeconds(1800),
                    'created_at' => Clock::now(),
                ]);
                $this->notifier->send($email, 'password_reset', [
                    'name' => $user['name'],
                    'link' => rtrim($this->publicUrl, '/').'/mot-de-passe/'.$token,
                ], $user['locale']);
            }
        }

        return new JsonResponse(['status' => 'sent', 'message' => 'Si un compte existe avec cette adresse, un lien vient d\'y être envoyé. Il est valable 30 minutes.'], 202);
    }

    public static function password(array $body): string
    {
        $p = $body['password'] ?? null;
        if (!is_string($p) || mb_strlen($p) < 8 || mb_strlen($p) > 200) {
            throw ApiException::invalid('password', 'Le mot de passe doit contenir au moins 8 caractères.');
        }

        return $p;
    }

    public static function ipHash(Request $request): string
    {
        return Ids::hashPersonal('ip|'.($request->getClientIp() ?? 'unknown'));
    }

    public static function locale(Request $request): string
    {
        return str_starts_with((string) $request->headers->get('Accept-Language', 'fr'), 'en') ? 'en' : 'fr';
    }
}
