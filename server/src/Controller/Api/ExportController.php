<?php

namespace App\Controller\Api;

use App\Export\DataExport;
use App\Http\ApiAuth;
use App\Http\ApiException;
use App\Notification\NotificationChannel;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\BinaryFileResponse;
use Symfony\Component\HttpFoundation\JsonResponse;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\HttpFoundation\Response;
use Symfony\Component\HttpFoundation\ResponseHeaderBag;
use Symfony\Component\Routing\Attribute\Route;

/** « Exporter toutes mes données » (FR-051) : réservé au propriétaire, lien envoyé à son e-mail. */
final class ExportController
{
    public function __construct(
        private readonly ApiAuth $auth,
        private readonly DataExport $exports,
        private readonly NotificationChannel $notifier,
        private readonly Connection $db,
        private readonly string $publicUrl,
    ) {
    }

    #[Route('/api/v1/exports', methods: ['POST'])]
    public function create(Request $request): JsonResponse
    {
        $ctx = $this->auth->require($request);
        $shopId = $ctx->requireShop();
        if ('owner' !== $ctx->role) {
            throw new ApiException(403, 'forbidden', 'Seul le propriétaire peut exporter toutes les données.');
        }
        $user = $this->db->fetchAssociative('SELECT name, email, locale FROM users WHERE id = ?', [$ctx->userId]);
        if (false === $user || null === $user['email'] || '' === $user['email']) {
            throw new ApiException(409, 'no_email', 'Ajoute une adresse e-mail à ton compte pour recevoir l’export.');
        }
        $token = $this->exports->create($shopId, $ctx->userId);
        $shop = (string) $this->db->fetchOne('SELECT name FROM shops WHERE id = ?', [$shopId]);
        $this->notifier->send((string) $user['email'], 'data_export', [
            'name' => $user['name'], 'shop' => $shop, 'days' => DataExport::DAYS,
            'link' => rtrim($this->publicUrl, '/').'/exports/'.$token,
        ], (string) ($user['locale'] ?? 'fr'), $shopId);

        return new JsonResponse(['status' => 'sent', 'message' => 'L’export est prêt : le lien de téléchargement vient d’être envoyé à ton adresse e-mail. Il est valable 7 jours.'], 202);
    }

    #[Route('/exports/{token}', methods: ['GET'])]
    public function download(string $token): Response
    {
        $file = $this->exports->fileFor($token);
        if (null === $file) {
            return new Response('Lien expiré ou inconnu. Demande un nouvel export depuis l’application Kolo.', 404, ['Content-Type' => 'text/plain; charset=utf-8']);
        }
        $r = new BinaryFileResponse($file);
        $r->setContentDisposition(ResponseHeaderBag::DISPOSITION_ATTACHMENT, 'kolo-export-'.date('Y-m-d').'.zip');
        $r->headers->set('Cache-Control', 'no-store');

        return $r;
    }
}
