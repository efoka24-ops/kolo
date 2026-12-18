<?php

namespace App\Tests\Admin;

use App\Admin\AdminInvitations;
use App\Admin\Totp;
use App\Tests\KoloTestCase;

/** Outils des tests du back-office : activer un agent, se connecter, envoyer un formulaire. */
abstract class AdminTestCase extends KoloTestCase
{
    protected const PASSWORD = 'un-mot-de-passe-solide';

    protected string $lastLink = '';

    /** Invite un agent, suit le lien, choisit le mot de passe et le code. Renvoie la clé TOTP. */
    protected function activate(string $email, string $name, string $role): string
    {
        $this->lastLink = parse_url(static::getContainer()->get(AdminInvitations::class)->invite($email, $name, $role, null), PHP_URL_PATH);
        $crawler = $this->client->request('GET', $this->lastLink);
        self::assertResponseIsSuccessful();
        self::assertStringContainsString('<svg', (string) $this->client->getResponse()->getContent());
        $secret = str_replace(' ', '', $crawler->filter('code.key')->text());
        $form = $crawler->selectButton('Activer mon compte')->form();
        $this->client->submit($form, ['password' => 'court', 'password_again' => 'court', 'code' => Totp::code($secret, Totp::step(time()))]);
        self::assertSelectorTextContains('.error', '12 caractères');
        $this->client->submit($form, ['password' => self::PASSWORD, 'password_again' => self::PASSWORD, 'code' => Totp::code($secret, Totp::step(time()))]);

        return $secret;
    }

    protected function password(string $email, string $password): void
    {
        $crawler = $this->client->request('GET', '/admin/connexion');
        $this->client->submit($crawler->selectButton('Continuer')->form(), ['email' => $email, 'password' => $password]);
    }

    protected function code(string $code): void
    {
        $crawler = $this->client->request('GET', '/admin/connexion/code');
        $this->client->submit($crawler->selectButton('Se connecter')->form(), ['code' => $code]);
    }

    protected function logout(): void
    {
        $crawler = $this->client->request('GET', '/admin');
        $this->client->submit($crawler->selectButton('Se déconnecter')->form());
    }

    protected function post(string $uri, array $fields = []): void
    {
        $this->client->request('GET', '/admin');
        $csrf = $this->client->getCrawler()->filter('input[name=_csrf]')->attr('value');
        $this->client->request('POST', $uri, $fields + ['_csrf' => $csrf]);
    }
}
