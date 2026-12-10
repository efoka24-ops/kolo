<?php

namespace App\Notification;

/**
 * Canal d'envoi interchangeable (FR-055b) : e-mail aujourd'hui, SMS plus tard.
 * Un envoi raté ne doit jamais bloquer la caisse : send() ne lève pas d'exception.
 */
interface NotificationChannel
{
    /**
     * @param string               $template nom du gabarit (welcome, signup_confirmed, password_reset, alert, support_copy…)
     * @param array<string, mixed> $context  variables du gabarit
     */
    public function send(string $recipient, string $template, array $context, string $locale = 'fr', ?string $shopId = null): bool;
}
