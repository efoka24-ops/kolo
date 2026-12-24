<?php

namespace App\Http;

use Symfony\Component\EventDispatcher\Attribute\AsEventListener;
use Symfony\Component\HttpKernel\Event\ResponseEvent;

/**
 * En-têtes de sécurité HTTP (T157) posés par l'application, sans dépendre de l'hébergeur :
 * HSTS en HTTPS, pas de devinette de type, pas d'affichage dans un cadre, permissions coupées,
 * et une politique de contenu stricte pour l'API et le back-office (aucun script externe).
 */
#[AsEventListener(event: 'kernel.response', priority: -10)]
final class SecurityHeaders
{
    public function __invoke(ResponseEvent $event): void
    {
        if (!$event->isMainRequest()) {
            return;
        }
        $request = $event->getRequest();
        $h = $event->getResponse()->headers;
        $path = $request->getPathInfo();

        $h->set('X-Content-Type-Options', 'nosniff');
        if (!$h->has('X-Frame-Options')) {
            $h->set('X-Frame-Options', 'DENY');
        }
        if (!$h->has('Referrer-Policy')) {
            $h->set('Referrer-Policy', 'strict-origin-when-cross-origin');
        }
        $h->set('Permissions-Policy', 'camera=(), microphone=(), geolocation=(), payment=()');
        if ($request->isSecure()) {
            $h->set('Strict-Transport-Security', 'max-age=31536000');
        }
        if (str_starts_with($path, '/api/')) {
            $h->set('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'");
        } elseif (str_starts_with($path, '/admin')) {
            $h->set('Content-Security-Policy', "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; form-action 'self'; frame-ancestors 'none'; base-uri 'none'; object-src 'none'");
            $h->set('X-Frame-Options', 'DENY');
            $h->set('Cache-Control', 'no-store, private');
        }
    }
}
