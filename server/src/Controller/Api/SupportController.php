<?php

namespace App\Controller\Api;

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

/** « Aide et support » de l'application (US22) : ticket `source=app` et copie à l'adresse de support. */
final class SupportController
{
    private const MAX_PER_HOUR = 5;

    public function __construct(
        private readonly ApiAuth $auth,
        private readonly Connection $db,
        private readonly NotificationChannel $notifier,
        private readonly string $supportInbox,
    ) {
    }

    #[Route('/api/v1/support', methods: ['POST'])]
    public function create(Request $request): JsonResponse
    {
        $ctx = $this->auth->require($request);
        $message = trim((string) (Json::body($request)['message'] ?? ''));
        if (mb_strlen($message) < 10) {
            throw ApiException::invalid('message', 'Décris ton problème en quelques mots (10 caractères au moins).');
        }
        $key = Ids::hashPersonal('user|'.$ctx->userId);
        if ((int) $this->db->fetchOne('SELECT COUNT(*) FROM support_tickets WHERE ip_hash = ? AND created_at > ?', [$key, Clock::inSeconds(-3600)]) >= self::MAX_PER_HOUR) {
            throw new ApiException(429, 'too_many_messages', 'Tu as déjà écrit plusieurs fois cette heure-ci : l’équipe te répond au plus vite.');
        }
        $user = $this->db->fetchAssociative('SELECT name, email, msisdn, locale FROM users WHERE id = ?', [$ctx->userId]) ?: ['name' => '', 'email' => null, 'msisdn' => null, 'locale' => 'fr'];
        $shop = null === $ctx->shopId ? null : $this->db->fetchOne('SELECT name FROM shops WHERE id = ?', [$ctx->shopId]);
        $id = Ids::new();
        $this->db->insert('support_tickets', [
            'id' => $id, 'source' => 'app', 'shop_id' => $ctx->shopId, 'name' => mb_substr((string) $user['name'], 0, 120),
            'email' => mb_strtolower((string) ($user['email'] ?? '')), 'msisdn' => $user['msisdn'],
            'message' => mb_substr($message, 0, 5000), 'status' => 'new', 'ip_hash' => $key, 'created_at' => Clock::now(),
        ]);
        $context = [
            'origin' => 'app', 'shop' => false === $shop ? null : $shop, 'name' => $user['name'], 'email' => $user['email'] ?? '—',
            'phone' => $user['msisdn'], 'message' => $message, 'locale_label' => strtoupper((string) ($user['locale'] ?? 'fr')),
            'subject' => 'Nouveau message de l’application Kolo',
        ];
        if (null !== $user['email'] && '' !== $user['email']) {
            $context['reply_to'] = $user['email'];
        }
        $this->notifier->send($this->supportInbox, 'support_copy', $context, 'fr', $ctx->shopId);

        return new JsonResponse(['status' => 'sent', 'ticket_id' => $id, 'message' => 'Message envoyé à l’équipe Kolo. On te répond par téléphone ou par e-mail.'], 201);
    }
}
