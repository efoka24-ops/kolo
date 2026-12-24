<?php

namespace App\Admin;

use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\HttpFoundation\Response;
use Twig\Environment;

/** Rendu des pages du back-office : menu, compteurs du menu, jeton anti-CSRF, message flash. */
final class AdminView
{
    public function __construct(
        private readonly Environment $twig,
        private readonly Connection $db,
        private readonly AdminAuth $auth,
    ) {
    }

    public function render(Request $request, array $admin, string $template, string $active, array $vars = [], int $status = 200): Response
    {
        $flash = $request->getSession()->getFlashBag()->get('admin');

        return new Response($this->twig->render($template, $vars + [
            'admin' => $admin,
            'role_label' => AdminAuth::ROLES[$admin['role']] ?? $admin['role'],
            'can' => [
                'support' => AdminAuth::can($admin, 'support'),
                'finance' => AdminAuth::can($admin, 'finance'),
                'size' => AdminAuth::can($admin, 'finance', 'commercial'),
                'subscriptions' => AdminAuth::can($admin, 'finance', 'support', 'commercial'),
                'super' => AdminAuth::can($admin),
            ],
            'active' => $active,
            'csrf' => $this->auth->csrf($request),
            'flash' => $flash[0] ?? null,
            'nav_counts' => [
                'alerts' => (int) $this->db->fetchOne("SELECT COUNT(*) FROM alerts WHERE status = 'open'"),
                'tickets' => (int) $this->db->fetchOne("SELECT COUNT(*) FROM support_tickets WHERE status = 'new'"),
                // Impayés et échéances sous 7 jours (spec 002).
                'subscriptions' => (int) $this->db->fetchOne("SELECT COUNT(*) FROM shops s WHERE s.status <> 'suspended' AND s.access_until IS NOT NULL AND s.access_until <= ?",
                    [\App\Billing\SubscriptionService::addDays(\App\Billing\SubscriptionService::today(), 7)]),
            ],
        ]), $status, ['X-Robots-Tag' => 'noindex, nofollow', 'Cache-Control' => 'no-store']);
    }

    public function flash(Request $request, string $message): void
    {
        $request->getSession()->getFlashBag()->add('admin', $message);
    }

    public function page(string $template, array $vars = [], int $status = 200): Response
    {
        return new Response($this->twig->render($template, $vars), $status, ['X-Robots-Tag' => 'noindex, nofollow', 'Cache-Control' => 'no-store']);
    }
}
