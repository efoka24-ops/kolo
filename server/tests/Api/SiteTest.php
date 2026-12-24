<?php

namespace App\Tests\Api;

use App\Tests\KoloTestCase;

final class SiteTest extends KoloTestCase
{
    public function testPublicPagesRenderInBothLanguages(): void
    {
        foreach (['/', '/tarifs', '/aide', '/conditions', '/confidentialite', '/contact', '/en', '/en/pricing', '/en/aide', '/en/conditions', '/en/confidentialite', '/en/contact'] as $path) {
            $this->client->request('GET', $path);
            self::assertSame(200, $this->status(), $path);
        }
        $this->client->request('GET', '/');
        $html = (string) $this->client->getResponse()->getContent();
        self::assertStringContainsString('dans ton téléphone', $html);
        self::assertStringContainsString('Ton nom, ton numéro, ton e-mail', $html);
        self::assertStringNotContainsString('code par SMS', $html);
        self::assertStringNotContainsString('PRIX À DÉFINIR', $html);
        self::assertStringContainsString('5 000 F', $html);
        self::assertLessThan(500_000, strlen($html));
        $this->client->request('GET', '/en');
        self::assertStringContainsString('in your phone', (string) $this->client->getResponse()->getContent());
    }

    public function testDemoPageShowsTheRealScreensInBothLanguages(): void
    {
        $this->client->request('GET', '/demo');
        self::assertSame(200, $this->status());
        $html = (string) $this->client->getResponse()->getContent();
        self::assertStringContainsString('Kolo en vrai, de bout en bout', $html);
        self::assertStringContainsString('/video/kolo-demo-fr.mp4', $html);
        self::assertStringContainsString('controlslist="nodownload', $html);
        self::assertFileExists(__DIR__.'/../../public/video/kolo-demo-fr.mp4');
        self::assertFileExists(__DIR__.'/../../public/video/kolo-demo-en.mp4');
        self::assertFileExists(__DIR__.'/../../public/video/kolo-demo-fr.webp');
        // Montage vertical pour les téléphones, avec son image d'attente.
        self::assertStringContainsString('/video/kolo-demo-fr-mobile.mp4', $html);
        foreach (['fr', 'en'] as $lang) {
            self::assertFileExists(__DIR__."/../../public/video/kolo-demo-$lang-mobile.mp4");
            self::assertFileExists(__DIR__."/../../public/video/kolo-demo-$lang-mobile.webp");
        }
        self::assertStringContainsString('preload="none"', $html);
        self::assertStringNotContainsString('/img/demo/', $html);
        $this->client->request('GET', '/en/demo');
        self::assertSame(200, $this->status());
        $en = (string) $this->client->getResponse()->getContent();
        self::assertStringContainsString('Kolo for real, end to end', $en);
        self::assertStringContainsString('/video/kolo-demo-en.mp4', $en);
        $this->client->request('GET', '/');
        self::assertStringContainsString('href="/demo"', (string) $this->client->getResponse()->getContent());
        $this->client->request('GET', '/en');
        self::assertStringContainsString('href="/en/demo"', (string) $this->client->getResponse()->getContent());
    }

    public function testRobotsAndSitemap(): void
    {
        $this->client->request('GET', '/robots.txt');
        $robots = (string) $this->client->getResponse()->getContent();
        self::assertStringContainsString('Disallow: /admin', $robots);
        self::assertStringContainsString('Disallow: /api', $robots);
        $this->client->request('GET', '/sitemap.xml');
        self::assertStringContainsString('/confidentialite</loc>', (string) $this->client->getResponse()->getContent());
    }

    public function testContactCreatesTicketAndCopiesSupportInbox(): void
    {
        $this->client->request('POST', '/nous-ecrire', ['name' => 'Jeanne', 'email' => 'jeanne@example.cm', 'phone' => '699 11 22 33', 'message' => 'Bonjour, je veux essayer Kolo dans ma boutique.']);
        self::assertSame(200, $this->status());
        self::assertStringContainsString('Message reçu', (string) $this->client->getResponse()->getContent());
        $ticket = $this->db->fetchAssociative('SELECT * FROM support_tickets');
        self::assertSame('site', $ticket['source']);
        self::assertSame('new', $ticket['status']);
        self::assertSame('support_copy', $this->db->fetchOne('SELECT template FROM outgoing_mails'));
        self::assertSame('sent', $this->db->fetchOne('SELECT status FROM outgoing_mails'));
    }

    public function testContactValidationHoneypotAndRateLimit(): void
    {
        $this->client->request('POST', '/nous-ecrire', ['name' => '', 'email' => 'pas-un-email', 'message' => 'court']);
        self::assertSame(422, $this->status());
        $this->client->request('POST', '/nous-ecrire', ['name' => 'Robot', 'email' => 'r@example.cm', 'message' => 'Achetez nos produits miracles', 'website' => 'http://spam']);
        self::assertSame(200, $this->status());
        self::assertSame(0, (int) $this->db->fetchOne('SELECT COUNT(*) FROM support_tickets'));
        for ($i = 0; $i < 3; ++$i) {
            $this->client->request('POST', '/nous-ecrire', ['name' => 'Jeanne', 'email' => 'jeanne@example.cm', 'message' => 'Message numéro '.$i.' assez long.']);
        }
        $this->client->request('POST', '/nous-ecrire', ['name' => 'Jeanne', 'email' => 'jeanne@example.cm', 'message' => 'Quatrième message de la même adresse.']);
        self::assertSame(429, $this->status());
    }

    public function testPasswordResetLinkWorksOnce(): void
    {
        $this->signup();
        $this->json('POST', '/api/v1/auth/password-reset', ['email' => 'awa@example.cm']);
        // Le lien en clair n'existe que dans l'e-mail : on en crée un connu pour le test.
        $token = str_repeat('ab', 32);
        $this->db->executeStatement('UPDATE password_resets SET token_hash = ? WHERE used_at IS NULL', [hash('sha256', $token)]);
        $this->client->request('GET', '/mot-de-passe/'.$token);
        self::assertSame(200, $this->status());
        $this->client->request('POST', '/mot-de-passe/'.$token, ['password' => 'nouveau-mdp-1', 'confirm' => 'autre']);
        self::assertStringContainsString('pas identiques', (string) $this->client->getResponse()->getContent());
        $this->client->request('POST', '/mot-de-passe/'.$token, ['password' => 'nouveau-mdp-1', 'confirm' => 'nouveau-mdp-1']);
        self::assertStringContainsString('Mot de passe changé', (string) $this->client->getResponse()->getContent());
        self::assertTrue(password_verify('nouveau-mdp-1', (string) $this->db->fetchOne('SELECT password_hash FROM users')));
        $this->client->request('GET', '/mot-de-passe/'.$token);
        self::assertSame(410, $this->status());
    }
}
