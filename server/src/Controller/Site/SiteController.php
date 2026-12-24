<?php

namespace App\Controller\Site;

use App\Http\ApiException;
use App\Http\Json;
use App\Notification\NotificationChannel;
use App\Site\Content;
use App\Support\Clock;
use App\Support\Ids;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\HttpFoundation\Response;
use Symfony\Component\Routing\Attribute\Route;
use Twig\Environment;

/** Site public (FR-056) : servi à la racine, FR par défaut, EN sous /en. */
final class SiteController
{
    private const PAGES = ['aide', 'conditions', 'confidentialite'];
    private const CONTACT_MAX_PER_HOUR = 3;

    public function __construct(
        private readonly Environment $twig,
        private readonly Connection $db,
        private readonly NotificationChannel $notifier,
        private readonly string $supportInbox,
        private readonly string $publicUrl,
    ) {
    }

    #[Route('/', name: 'home_fr', methods: ['GET'])]
    #[Route('/en', name: 'home_en', methods: ['GET'], defaults: ['_locale' => 'en'])]
    public function home(Request $request, string $_locale = 'fr'): Response
    {
        return $this->render('site/home.html.twig', $_locale, $request, 'home', ['plans' => $this->plans()]);
    }

    #[Route('/tarifs', name: 'pricing_fr', methods: ['GET'])]
    #[Route('/en/pricing', name: 'pricing_en', methods: ['GET'], defaults: ['_locale' => 'en'])]
    public function pricing(Request $request, string $_locale = 'fr'): Response
    {
        return $this->render('site/pricing.html.twig', $_locale, $request, 'pricing', ['plans' => $this->plans()]);
    }

    #[Route('/demo', name: 'demo_fr', methods: ['GET'])]
    #[Route('/en/demo', name: 'demo_en', methods: ['GET'], defaults: ['_locale' => 'en'])]
    public function demo(Request $request, string $_locale = 'fr'): Response
    {
        return $this->render('site/demo.html.twig', $_locale, $request, 'demo');
    }

    #[Route('/{page}', name: 'page_fr', methods: ['GET'], requirements: ['page' => 'aide|conditions|confidentialite'])]
    #[Route('/en/{page}', name: 'page_en', methods: ['GET'], requirements: ['page' => 'aide|conditions|confidentialite'], defaults: ['_locale' => 'en'])]
    public function page(Request $request, string $page, string $_locale = 'fr'): Response
    {
        return $this->render(sprintf('site/%s.html.twig', $page), $_locale, $request, $page);
    }

    #[Route('/contact', name: 'contact_fr', methods: ['GET', 'POST'])]
    #[Route('/en/contact', name: 'contact_en', methods: ['GET', 'POST'], defaults: ['_locale' => 'en'])]
    // Le pare-feu de l'hébergeur refuse tout POST vers une URL contenant « contact » : le formulaire envoie ici.
    #[Route('/nous-ecrire', name: 'contact_post_fr', methods: ['GET', 'POST'])]
    #[Route('/en/nous-ecrire', name: 'contact_post_en', methods: ['GET', 'POST'], defaults: ['_locale' => 'en'])]
    public function contact(Request $request, string $_locale = 'fr'): Response
    {
        $t = Content::get($_locale)['contact'];
        $values = ['name' => '', 'email' => '', 'phone' => '', 'message' => ''];
        $errors = [];
        $state = null;
        if ($request->isMethod('POST')) {
            foreach ($values as $k => $_) {
                $values[$k] = trim((string) $request->request->get($k, ''));
            }
            // Champ piège : un robot le remplit, un humain ne le voit pas. On fait comme si tout allait bien.
            if ('' !== (string) $request->request->get('website', '')) {
                return $this->render('site/contact.html.twig', $_locale, $request, 'contact', ['values' => [], 'errors' => [], 'state' => 'sent'], 200);
            }
            $ipHash = Ids::hashPersonal('ip|'.($request->getClientIp() ?? 'unknown'));
            $recent = (int) $this->db->fetchOne('SELECT COUNT(*) FROM support_tickets WHERE ip_hash = ? AND created_at > ?', [$ipHash, Clock::inSeconds(-3600)]);
            if ($recent >= self::CONTACT_MAX_PER_HOUR) {
                $state = 'limit';
            } else {
                $errors = $this->validateContact($values);
                if ([] === $errors) {
                    $this->db->insert('support_tickets', [
                        'id' => Ids::new(), 'source' => 'site', 'name' => mb_substr($values['name'], 0, 120),
                        'email' => mb_strtolower($values['email']), 'msisdn' => '' === $values['phone'] ? null : $values['phone'],
                        'message' => mb_substr($values['message'], 0, 5000), 'status' => 'new', 'ip_hash' => $ipHash, 'created_at' => Clock::now(),
                    ]);
                    $this->notifier->send($this->supportInbox, 'support_copy', [
                        'name' => $values['name'], 'email' => $values['email'], 'phone' => $values['phone'],
                        'message' => $values['message'], 'locale_label' => strtoupper($_locale), 'reply_to' => $values['email'],
                    ], 'fr');
                    $state = 'sent';
                    $values = ['name' => '', 'email' => '', 'phone' => '', 'message' => ''];
                }
            }
        }

        return $this->render('site/contact.html.twig', $_locale, $request, 'contact', ['values' => $values, 'errors' => $errors, 'state' => $state], 'limit' === $state ? 429 : ([] === $errors ? 200 : 422));
    }

    /** Lien de réinitialisation envoyé par e-mail (FR-001), valable 30 minutes, usage unique. */
    #[Route('/mot-de-passe/{token}', name: 'password_reset', methods: ['GET', 'POST'], requirements: ['token' => '[a-f0-9]{64}'])]
    public function passwordReset(Request $request, string $token): Response
    {
        $row = $this->db->fetchAssociative('SELECT r.*, u.locale FROM password_resets r JOIN users u ON u.id = r.user_id WHERE r.token_hash = ?', [hash('sha256', $token)]);
        $locale = false === $row ? 'fr' : ($row['locale'] ?? 'fr');
        $valid = false !== $row && null === $row['used_at'] && $row['expires_at'] > Clock::now();
        $state = $valid ? 'form' : 'invalid';
        $error = null;
        if ($valid && $request->isMethod('POST')) {
            $p = (string) $request->request->get('password', '');
            if (mb_strlen($p) < 8 || mb_strlen($p) > 200) {
                $error = 'short';
            } elseif ($p !== (string) $request->request->get('confirm', '')) {
                $error = 'mismatch';
            } else {
                $now = Clock::now();
                $this->db->transactional(function (Connection $db) use ($row, $p, $now): void {
                    $db->update('users', ['password_hash' => password_hash($p, PASSWORD_DEFAULT), 'updated_at' => $now], ['id' => $row['user_id']]);
                    $db->update('password_resets', ['used_at' => $now], ['id' => $row['id']]);
                    // Les téléphones déjà connectés restent connectés : la caisse ne doit pas s'arrêter.
                });
                $state = 'done';
            }
        }
        $response = $this->render('site/password_reset.html.twig', $locale, $request, 'reset', ['state' => $state, 'error' => $error], 'invalid' === $state ? 410 : 200);
        $response->headers->set('X-Robots-Tag', 'noindex');
        $response->headers->set('Referrer-Policy', 'no-referrer');

        return $response;
    }

    #[Route('/robots.txt', methods: ['GET'])]
    public function robots(): Response
    {
        $base = rtrim($this->publicUrl, '/');

        return new Response("User-agent: *\nDisallow: /admin\nDisallow: /api\nDisallow: /deploy\nDisallow: /mot-de-passe\n\nSitemap: $base/sitemap.xml\n", 200, ['Content-Type' => 'text/plain; charset=UTF-8']);
    }

    #[Route('/sitemap.xml', methods: ['GET'])]
    public function sitemap(): Response
    {
        $base = rtrim($this->publicUrl, '/');
        $paths = ['/', '/tarifs', '/aide', '/conditions', '/confidentialite', '/contact', '/demo', '/en', '/en/pricing', '/en/demo', '/en/aide', '/en/conditions', '/en/confidentialite', '/en/contact'];
        $xml = '<?xml version="1.0" encoding="UTF-8"?>'."\n".'<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'."\n";
        foreach ($paths as $p) {
            $xml .= '  <url><loc>'.htmlspecialchars($base.$p, ENT_XML1).'</loc></url>'."\n";
        }

        return new Response($xml.'</urlset>'."\n", 200, ['Content-Type' => 'application/xml; charset=UTF-8']);
    }

    private function validateContact(array $v): array
    {
        $errors = [];
        if ('' === $v['name'] || mb_strlen($v['name']) > 120) {
            $errors['name'] = true;
        }
        if (false === filter_var($v['email'], FILTER_VALIDATE_EMAIL) || mb_strlen($v['email']) > 190) {
            $errors['email'] = true;
        }
        if ('' !== $v['phone']) {
            try {
                Json::msisdn(['msisdn' => $v['phone']]);
            } catch (ApiException) {
                $errors['phone'] = true;
            }
        }
        if (mb_strlen($v['message']) < 10 || mb_strlen($v['message']) > 5000) {
            $errors['message'] = true;
        }

        return $errors;
    }

    /** Paliers publiés : un palier sans prix n'est jamais affiché (pas de « [PRIX À DÉFINIR] » en ligne). */
    private function plans(): array
    {
        try {
            return $this->db->fetchAllAssociative('SELECT * FROM plans WHERE active = ? AND price_fcfa IS NOT NULL ORDER BY sort', [true], ['boolean']);
        } catch (\Throwable) {
            return [];
        }
    }

    private function render(string $template, string $locale, Request $request, string $page, array $vars = [], int $status = 200): Response
    {
        $locale = 'en' === $locale ? 'en' : 'fr';
        $request->setLocale($locale);
        $html = $this->twig->render($template, $vars + [
            't' => Content::get($locale),
            'locale' => $locale,
            'page' => $page,
            'prefix' => 'en' === $locale ? '/en' : '',
            'public_url' => rtrim($this->publicUrl, '/'),
            'year' => (int) gmdate('Y'),
        ]);

        return new Response($html, $status, [
            'Content-Language' => $locale,
            'X-Content-Type-Options' => 'nosniff',
            'X-Frame-Options' => 'DENY',
        ]);
    }
}
