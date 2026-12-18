<?php

namespace App\Tests\Admin;

use App\Admin\AdminInvitations;
use App\Admin\AdminMetrics;
use App\Admin\Totp;
use App\Support\Ids;
use App\Tests\KoloTestCase;

/** Back-office Super admin TRU GROUP (US22) : connexion à deux facteurs, rôles, pages, suspension. */
final class AdminTest extends KoloTestCase
{
    private const PASSWORD = 'un-mot-de-passe-solide';

    public function testTotpMatchesRfc6238Vectors(): void
    {
        $secret = Totp::base32('12345678901234567890');
        self::assertSame('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ', $secret);
        self::assertSame('287082', Totp::code($secret, Totp::step(59)));
        self::assertSame('081804', Totp::code($secret, Totp::step(1111111109)));
        self::assertSame('005924', Totp::code($secret, Totp::step(1234567890)));
        self::assertSame('12345678901234567890', Totp::unbase32($secret));
        $step = Totp::step(1234567890);
        self::assertSame($step, Totp::verify($secret, '005 924', 1234567890));
        self::assertNull(Totp::verify($secret, '005924', 1234567890, $step), 'un code ne sert qu’une fois');
        self::assertNull(Totp::verify($secret, '005924', 1234567890 + 120), 'trop vieux');
    }

    public function testInvitationThenTwoFactorLogin(): void
    {
        $this->client->request('GET', '/admin');
        self::assertResponseRedirects('/admin/connexion');

        $secret = $this->activate('emma@trugroup.cm', 'Emmanuel F.', 'super_admin');
        self::assertResponseRedirects('/admin');
        $this->client->request('GET', '/admin');
        self::assertResponseIsSuccessful();
        self::assertSelectorTextContains('h1', 'Bonjour Emmanuel');
        self::assertSame('noindex, nofollow', $this->client->getResponse()->headers->get('X-Robots-Tag'));
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM outgoing_mails WHERE template = 'admin_invite'"));
        self::assertStringNotContainsString(self::PASSWORD, (string) $this->db->fetchOne('SELECT password_hash FROM admin_users'));

        // Le lien ne sert qu'une fois.
        $this->logout();
        $this->client->request('GET', $this->lastLink);
        self::assertResponseStatusCodeSame(410);

        // Mot de passe juste, puis code : le code de l'activation ne resservira pas, le suivant oui.
        $this->password('emma@trugroup.cm', self::PASSWORD);
        self::assertResponseRedirects('/admin/connexion/code');
        $used = (int) $this->db->fetchOne('SELECT totp_last_step FROM admin_users');
        $this->code(Totp::code($secret, $used));
        self::assertSelectorTextContains('.error', 'Code incorrect');
        $this->code(Totp::code($secret, max($used + 1, Totp::step(time()))));
        self::assertResponseRedirects('/admin');
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM admin_audit_entries WHERE action = 'login'"));
    }

    public function testFiveWrongPasswordsLockTheAccount(): void
    {
        $this->activate('emma@trugroup.cm', 'Emmanuel F.', 'super_admin');
        $this->logout();
        for ($i = 0; $i < 5; ++$i) {
            $this->password('emma@trugroup.cm', 'mauvais-mot-de-passe');
            self::assertSelectorTextContains('.error', 'incorrect');
        }
        $this->password('emma@trugroup.cm', self::PASSWORD);
        self::assertSelectorTextContains('.error', 'Trop d’essais');
        $this->password('inconnu@trugroup.cm', self::PASSWORD);
        self::assertSelectorTextContains('.error', 'Adresse ou mot de passe incorrect', 'ne dit pas si l’adresse existe');
    }

    public function testFormsRequireTheCsrfToken(): void
    {
        $this->activate('emma@trugroup.cm', 'Emmanuel F.', 'super_admin');
        [, , , $shop] = $this->owner();
        $this->client->request('POST', "/admin/commercants/$shop/suspendre", ['reason' => 'test sans jeton']);
        self::assertResponseStatusCodeSame(403);
        self::assertNotSame('suspended', $this->db->fetchOne('SELECT status FROM shops WHERE id = ?', [$shop]));
    }

    public function testSupportSuspendsAShopAndTheApiRefusesItUntilReactivated(): void
    {
        [$token, $owner, $device, $shop] = $this->owner();
        $this->activate('aline@trugroup.cm', 'Aline', 'support');
        $this->client->request('GET', "/admin/commercants/$shop");
        self::assertResponseIsSuccessful();
        self::assertSelectorTextContains('h1', 'Boutique Awa');
        self::assertSelectorTextContains('main', 'non vérifié');

        $this->post("/admin/commercants/$shop/suspendre", ['reason' => '']);
        self::assertNotSame('suspended', $this->db->fetchOne('SELECT status FROM shops WHERE id = ?', [$shop]), 'motif obligatoire');
        $this->post("/admin/commercants/$shop/suspendre", ['reason' => 'Fraude signalée']);
        self::assertSame('suspended', $this->db->fetchOne('SELECT status FROM shops WHERE id = ?', [$shop]));
        $this->json('GET', '/api/v1/sync/pull', [], $token);
        self::assertSame(403, $this->status());
        self::assertStringContainsString('shop_suspended', (string) $this->client->getResponse()->getContent());

        $this->post("/admin/commercants/$shop/reactiver");
        self::assertSame('active', $this->db->fetchOne('SELECT status FROM shops WHERE id = ?', [$shop]));
        $this->json('GET', '/api/v1/sync/pull', [], $token);
        self::assertSame(200, $this->status());
        $actions = $this->db->fetchFirstColumn("SELECT action FROM admin_audit_entries WHERE target_type = 'shop' ORDER BY id");
        self::assertSame(['shop_suspended', 'shop_reactivated'], $actions);
        self::assertSame('Fraude signalée', $this->db->fetchOne("SELECT details FROM admin_audit_entries WHERE action = 'shop_suspended'"));
    }

    public function testReadOnlyAgentCanLookButNotAct(): void
    {
        [, , , $shop] = $this->owner();
        $this->activate('lea@trugroup.cm', 'Léa', 'read_only');
        foreach (['/admin', '/admin/commercants', "/admin/commercants/$shop", '/admin/alertes', '/admin/plans'] as $page) {
            $this->client->request('GET', $page);
            self::assertResponseIsSuccessful($page);
        }
        foreach (['/admin/equipe', '/admin/support', '/admin/supervision'] as $page) {
            $this->client->request('GET', $page);
            self::assertResponseStatusCodeSame(403, $page);
        }
        $this->post("/admin/commercants/$shop/suspendre", ['reason' => 'Je ne devrais pas pouvoir']);
        self::assertResponseStatusCodeSame(403);
        $this->post('/admin/plans', ['price_standard' => '1']);
        self::assertResponseStatusCodeSame(403);
        self::assertSame(5000, (int) $this->db->fetchOne("SELECT price_fcfa FROM plans WHERE code = 'standard'"));
    }

    public function testSuperAdminPagesWork(): void
    {
        [, , , $shop] = $this->owner();
        $this->db->insert('support_tickets', ['id' => Ids::new(), 'source' => 'site', 'name' => 'Paul', 'email' => 'paul@example.cm', 'message' => 'Bonjour, une question.', 'status' => 'new', 'created_at' => gmdate('Y-m-d\TH:i:s.000\Z')]);
        $this->activate('emma@trugroup.cm', 'Emmanuel F.', 'super_admin');
        foreach (['/admin?periode=semaine', '/admin?periode=lancement', '/admin/commercants?q=awa', '/admin/commercants?filtre=risque', '/admin/equipe', '/admin/support', '/admin/supervision'] as $page) {
            $this->client->request('GET', $page);
            self::assertResponseIsSuccessful($page);
        }
        $this->client->request('GET', '/admin/commercants?q=awa');
        self::assertSelectorTextContains('table', 'Boutique Awa');

        $this->post('/admin/plans', ['price_basique' => '0', 'price_standard' => '6 000', 'price_premium' => '']);
        self::assertSame(6000, (int) $this->db->fetchOne("SELECT price_fcfa FROM plans WHERE code = 'standard'"));
        self::assertSame('5000 → 6000 F', $this->db->fetchOne("SELECT details FROM admin_audit_entries WHERE action = 'plan_price_changed'"));

        $this->post('/admin/equipe', ['action' => 'invite', 'name' => 'Aline', 'email' => 'aline@trugroup.cm', 'role' => 'support']);
        self::assertSame('invited', $this->db->fetchOne("SELECT status FROM admin_users WHERE email = 'aline@trugroup.cm'"));

        $ticket = $this->db->fetchOne('SELECT id FROM support_tickets');
        $this->post('/admin/support', ['id' => $ticket, 'status' => 'open']);
        self::assertSame('open', $this->db->fetchOne('SELECT status FROM support_tickets'));
    }

    public function testOverviewMetrics(): void
    {
        [$token, $owner, $device, $shop] = $this->owner();
        $session = Ids::new();
        $this->push($token, $device, [$this->event($device, $shop, $owner, 'cash_session.opened', ['session_id' => $session, 'opening_float' => 0], $session)]);
        $now = gmdate('Y-m-d\TH:i:s.000\Z');
        foreach ([['validated', 3000, 'cash'], ['validated', 2000, 'mobile_money'], ['cancelled', 1000, 'cash']] as [$status, $total, $method]) {
            $sale = Ids::new();
            $this->db->insert('sales', ['id' => $sale, 'shop_id' => $shop, 'session_id' => $session, 'device_id' => $device, 'user_id' => $owner,
                'ticket_no' => 'C01-'.substr($sale, 0, 6), 'subtotal' => $total, 'total' => $total, 'status' => $status, 'occurred_at' => $now]);
            $this->db->insert('payments', ['id' => Ids::new(), 'sale_id' => $sale, 'method' => $method, 'amount' => $total, 'status' => 'confirmed']);
        }
        $m = static::getContainer()->get(AdminMetrics::class)->overview('mois');
        self::assertSame(1, $m['active_shops']);
        self::assertSame(1, $m['new_shops']);
        self::assertSame(5000, $m['cashed']);
        self::assertSame(2000, $m['cashed_mobile_money']);
        self::assertEquals(33.3, $m['cancel_rate']);
        self::assertSame(['cash' => 3000, 'mobile_money' => 2000, 'credit' => 0], $m['methods']);
        self::assertSame(1, end($m['weeks'])['signups']);
        self::assertSame(1, end($m['weeks'])['active']);
        self::assertSame([1, 1, 1, 1], array_column($m['funnel'], 'count'), 'compte, commerce, vente, actif');
        self::assertEquals(100.0, $m['sync']['fresh_percent']);
    }

    public function testDeployTokenInvitesTheFirstSuperAdminWithoutShowingTheLink(): void
    {
        $this->client->request('POST', '/deploy/admin-invite', [], [], ['CONTENT_TYPE' => 'application/json'], '{"email":"emma@trugroup.cm","name":"Emmanuel F."}');
        self::assertResponseStatusCodeSame(404);
        $this->client->request('POST', '/deploy/admin-invite', [], [], ['CONTENT_TYPE' => 'application/json', 'HTTP_X_DEPLOY_TOKEN' => 'test-deploy-token-0123456789abcdef0123'], '{"email":"emma@trugroup.cm","name":"Emmanuel F."}');
        self::assertResponseIsSuccessful();
        $body = (string) $this->client->getResponse()->getContent();
        self::assertStringNotContainsString('/admin/invitation/', $body);
        self::assertSame('super_admin', $this->db->fetchOne("SELECT role FROM admin_users WHERE email = 'emma@trugroup.cm'"));
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM outgoing_mails WHERE template = 'admin_invite' AND status = 'sent'"));
    }

    private string $lastLink = '';

    /** Invite un agent, suit le lien, choisit le mot de passe et le code. Renvoie la clé TOTP. */
    private function activate(string $email, string $name, string $role): string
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

    private function password(string $email, string $password): void
    {
        $crawler = $this->client->request('GET', '/admin/connexion');
        $this->client->submit($crawler->selectButton('Continuer')->form(), ['email' => $email, 'password' => $password]);
    }

    private function code(string $code): void
    {
        $crawler = $this->client->request('GET', '/admin/connexion/code');
        $this->client->submit($crawler->selectButton('Se connecter')->form(), ['code' => $code]);
    }

    private function logout(): void
    {
        $crawler = $this->client->request('GET', '/admin');
        $this->client->submit($crawler->selectButton('Se déconnecter')->form());
    }

    private function post(string $uri, array $fields = []): void
    {
        $this->client->request('GET', '/admin');
        $csrf = $this->client->getCrawler()->filter('input[name=_csrf]')->attr('value');
        $this->client->request('POST', $uri, $fields + ['_csrf' => $csrf]);
    }
}
