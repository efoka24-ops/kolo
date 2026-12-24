<?php

namespace App\Notification;

use App\Support\Clock;
use App\Support\Ids;
use Doctrine\DBAL\Connection;
use Psr\Log\LoggerInterface;
use Symfony\Component\Mailer\MailerInterface;
use Symfony\Component\Mime\Address;
use Symfony\Component\Mime\Email;
use Twig\Environment;

/**
 * E-mails envoyés depuis noreply@trugroup.cm (FR-055).
 * Chaque envoi est journalisé dans outgoing_mails sans l'adresse en clair (constitution IV).
 */
final class MailChannel implements NotificationChannel
{
    private const SUBJECTS = [
        'fr' => [
            'signup_confirmed' => 'Bienvenue sur Kolo',
            'welcome' => 'Vous êtes ajouté à une caisse Kolo',
            'password_reset' => 'Kolo : choisir un nouveau mot de passe',
            'alert' => 'Kolo : une alerte sur votre commerce',
            'support_copy' => 'Nouveau message du site Kolo',
            'admin_invite' => 'Votre accès au back-office Kolo',
            'subscription_receipt' => 'Kolo : reçu de votre abonnement',
            'subscription_reminder' => 'Kolo : votre abonnement arrive à échéance',
            'data_export' => 'Kolo : l’export de vos données est prêt',
        ],
        'en' => [
            'signup_confirmed' => 'Welcome to Kolo',
            'welcome' => 'You have been added to a Kolo till',
            'password_reset' => 'Kolo: choose a new password',
            'alert' => 'Kolo: an alert about your shop',
            'support_copy' => 'New message from the Kolo website',
            'admin_invite' => 'Your access to the Kolo back-office',
            'subscription_receipt' => 'Kolo: your subscription receipt',
            'subscription_reminder' => 'Kolo: your subscription is due soon',
            'data_export' => 'Kolo: your data export is ready',
        ],
    ];

    public function __construct(
        private readonly MailerInterface $mailer,
        private readonly Environment $twig,
        private readonly Connection $db,
        private readonly LoggerInterface $logger,
        private readonly string $mailFrom,
    ) {
    }

    public function send(string $recipient, string $template, array $context, string $locale = 'fr', ?string $shopId = null): bool
    {
        $locale = in_array($locale, ['fr', 'en'], true) ? $locale : 'fr';
        $id = Ids::new();
        $this->db->insert('outgoing_mails', [
            'id' => $id,
            'shop_id' => $shopId,
            'template' => $template,
            'recipient_hash' => Ids::hashPersonal($recipient),
            'locale' => $locale,
            'status' => 'queued',
            'attempts' => 1,
            'created_at' => Clock::now(),
        ]);

        try {
            $vars = $context + ['locale' => $locale];
            $email = (new Email())
                ->from(new Address($this->mailFrom, 'Kolo'))
                ->to($recipient)
                ->subject($context['subject'] ?? self::SUBJECTS[$locale][$template] ?? 'Kolo')
                ->text($this->twig->render(sprintf('emails/%s.txt.twig', $template), $vars))
                ->html($this->twig->render(sprintf('emails/%s.html.twig', $template), $vars));
            if (isset($context['reply_to']) && is_string($context['reply_to'])) {
                $email->replyTo($context['reply_to']);
            }
            $this->mailer->send($email);
            $this->db->update('outgoing_mails', ['status' => 'sent', 'sent_at' => Clock::now()], ['id' => $id]);

            return true;
        } catch (\Throwable $e) {
            $this->logger->warning('Envoi d\'e-mail impossible', ['template' => $template, 'error' => $e::class]);
            $this->db->update('outgoing_mails', ['status' => 'failed', 'error' => mb_substr($e::class.': '.preg_replace('/[^\s<>"@]+@[^\s<>"]+/', '[e-mail]', $e->getMessage()), 0, 250)], ['id' => $id]);

            return false;
        }
    }
}
