<?php

namespace App\Tests\Admin;

use App\Billing\SubscriptionService;

/** Spec 002 au back-office : taille et montant, paiement, annulation, droits, pages. */
final class AdminSubscriptionTest extends AdminTestCase
{
    public function testFinanceSetsSizeRecordsPaymentAndSuperAdminCancels(): void
    {
        [, , , $shop] = $this->owner();
        $this->activate('fanny@trugroup.cm', 'Fanny', 'finance');
        $this->client->request('GET', "/admin/commercants/$shop");
        self::assertResponseIsSuccessful();
        self::assertSelectorTextContains('#abonnement + section', 'En essai');

        $this->post("/admin/commercants/$shop/taille", ['size' => 'moyenne', 'fee' => '']);
        self::assertSame('moyenne', $this->db->fetchOne('SELECT plan_code FROM shops'));
        self::assertNull($this->db->fetchOne('SELECT monthly_fee_fcfa FROM shops'));
        $this->post("/admin/commercants/$shop/taille", ['size' => 'moyenne', 'fee' => '4 000']);
        self::assertSame(4000, (int) $this->db->fetchOne('SELECT monthly_fee_fcfa FROM shops'));
        $this->post("/admin/commercants/$shop/taille", ['size' => 'enorme', 'fee' => '']);
        self::assertSame('moyenne', $this->db->fetchOne('SELECT plan_code FROM shops'), 'taille inconnue refusée');

        $this->db->update('shops', ['trial_ends_at' => '2026-01-01'], ['id' => $shop]);
        static::getContainer()->get(SubscriptionService::class)->recompute($shop);
        $this->client->request('GET', '/admin/commercants?filtre=impayes');
        self::assertSelectorTextContains('table', 'Boutique Awa');

        $this->post("/admin/commercants/$shop/paiement", ['months' => '3', 'amount' => '', 'method' => 'trugroup_money', 'reference' => '']);
        self::assertSame(0, (int) $this->db->fetchOne('SELECT COUNT(*) FROM subscription_entries'), 'référence obligatoire pour TRU GROUP Money');
        $this->post("/admin/commercants/$shop/paiement", ['months' => '3', 'amount' => '', 'method' => 'trugroup_money', 'reference' => 'SG-777']);
        self::assertSame(12000, (int) $this->db->fetchOne('SELECT amount_fcfa FROM subscription_entries'), 'montant × durée par défaut');
        self::assertGreaterThanOrEqual(SubscriptionService::today(), $this->db->fetchOne('SELECT access_until FROM shops'));
        self::assertSame('subscription_paid', $this->db->fetchOne("SELECT action FROM admin_audit_entries WHERE action LIKE 'subscription_paid'"));

        $entry = (string) $this->db->fetchOne('SELECT id FROM subscription_entries');
        $this->post("/admin/commercants/$shop/abonnement/$entry/annuler", ['reason' => 'Erreur de saisie']);
        self::assertResponseStatusCodeSame(403, 'seul le Super admin annule');

        $this->client->request('GET', '/admin/abonnements');
        self::assertResponseIsSuccessful();
        self::assertSelectorTextContains('main', 'SG-777');

        $this->logout();
        $this->activate('emma@trugroup.cm', 'Emma', 'super_admin');
        $this->post("/admin/commercants/$shop/abonnement/$entry/annuler", ['reason' => 'Erreur de saisie']);
        self::assertNotNull($this->db->fetchOne('SELECT cancelled_at FROM subscription_entries'));
        self::assertSame('2026-01-01', $this->db->fetchOne('SELECT access_until FROM shops'), 'retour à l’impayé');
        $this->client->request('GET', "/admin/commercants/$shop");
        self::assertSelectorTextContains('#abonnement ~ .table', 'Annulée');
    }

    public function testSupportSeesButCannotChargeAndPlansPageShowsSizes(): void
    {
        [, , , $shop] = $this->owner();
        $this->activate('aline@trugroup.cm', 'Aline', 'support');
        $this->client->request('GET', "/admin/commercants/$shop");
        self::assertSelectorTextContains('#abonnement + section', 'Seuls les rôles Super admin, Finance et Commercial');
        $this->post("/admin/commercants/$shop/taille", ['size' => 'grande', 'fee' => '']);
        self::assertResponseStatusCodeSame(403);
        $this->client->request('GET', '/admin/plans');
        self::assertSelectorTextContains('.plans', 'Moyenne boutique');
        self::assertSelectorTextNotContains('.plans', 'Basique');
        $this->client->request('GET', '/');
        self::assertSelectorTextContains('#tarifs', '3 mois');
    }

    public function testSuperAdminRenamesCreatesAndHidesSizesAndSetsTheGracePeriod(): void
    {
        [, , , $shop] = $this->owner();
        $this->activate('emma@trugroup.cm', 'Emma', 'super_admin');
        $this->post('/admin/plans', ['name_moyenne' => 'Boutique de quartier', 'price_moyenne' => '4500', 'new_name' => 'Supérette', 'new_price' => '15 000']);
        self::assertSame('Boutique de quartier', $this->db->fetchOne("SELECT name FROM plans WHERE code = 'moyenne'"));
        self::assertSame(4500, (int) $this->db->fetchOne("SELECT price_fcfa FROM plans WHERE code = 'moyenne'"));
        self::assertSame(15000, (int) $this->db->fetchOne("SELECT price_fcfa FROM plans WHERE name = 'Supérette'"));
        $this->post('/admin/plans', ['hide_grande' => '1', 'hide_petite' => '1']);
        self::assertFalse((bool) $this->db->fetchOne("SELECT active FROM plans WHERE code = 'grande'"));
        self::assertTrue((bool) $this->db->fetchOne("SELECT active FROM plans WHERE code = 'petite'"), 'taille utilisée : jamais masquée');

        $this->db->update('shops', ['trial_ends_at' => SubscriptionService::addDays(SubscriptionService::today(), -10)], ['id' => $shop]);
        static::getContainer()->get(SubscriptionService::class)->recompute($shop);
        $this->client->request('GET', '/admin/commercants?filtre=retard');
        self::assertSelectorTextContains('table', 'En retard');
        $this->post('/admin/regles', ['grace_days' => '5']);
        self::assertSame('unpaid', static::getContainer()->get(SubscriptionService::class)->state(static::getContainer()->get(SubscriptionService::class)->shop($shop)), 'nouveau délai appliqué à tous');
    }
}
