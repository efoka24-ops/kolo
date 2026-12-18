<?php

namespace App\Tests\Admin;

use App\Support\Ids;
use App\Support\Rules;

/** Back-office (suite) : règles, abonnements, paiements, communication, prolongation, transfert, export. */
final class AdminOpsTest extends AdminTestCase
{
    public function testRulesAreBoundedAuditedAndReservedToSuperAdmin(): void
    {
        self::assertSame(10, Rules::value($this->db, 'cancel_ratio_percent'), 'valeur de la spécification par défaut');
        $this->activate('emma@trugroup.cm', 'Emmanuel F.', 'super_admin');
        $this->client->request('GET', '/admin/regles');
        self::assertResponseIsSuccessful();
        $this->post('/admin/regles', ['cancel_ratio_percent' => '20', 'cash_gap_alert_fcfa' => '500', 'stale_sync_hours' => '9999', 'pin_alert_every' => 'abc']);
        self::assertSame(20, Rules::value($this->db, 'cancel_ratio_percent'));
        self::assertSame(500, Rules::value($this->db, 'cash_gap_alert_fcfa'));
        self::assertSame(720, Rules::value($this->db, 'stale_sync_hours'), 'borné au maximum');
        self::assertSame(10, Rules::value($this->db, 'pin_alert_every'), 'valeur invalide ignorée');
        self::assertSame('10 → 20', $this->db->fetchOne("SELECT details FROM admin_audit_entries WHERE target_id = 'cancel_ratio_percent'"));

        $this->logout();
        $this->activate('lea@trugroup.cm', 'Léa', 'read_only');
        $this->post('/admin/regles', ['cancel_ratio_percent' => '90']);
        self::assertResponseStatusCodeSame(403);
        self::assertSame(20, Rules::value($this->db, 'cancel_ratio_percent'));
    }

    public function testCashGapUnderTheThresholdRaisesNoAlert(): void
    {
        [$token, $owner, $device, $shop] = $this->owner();
        $this->db->insert('settings', ['name' => 'cash_gap_alert_fcfa', 'value' => '1000', 'updated_at' => gmdate('c')]);
        $session = Ids::new();
        $acks = $this->push($token, $device, [
            $this->event($device, $shop, $owner, 'cash_session.opened', ['session_id' => $session, 'opening_float' => 5000], $session),
            $this->event($device, $shop, $owner, 'cash_session.closed', ['session_id' => $session, 'counted' => 4500, 'theoretical' => 5000, 'gap' => -500, 'gap_confirmed' => true], $session),
        ]);
        self::assertSame(['applied', 'applied'], array_column($acks['acks'], 'status'), json_encode($acks));
        self::assertSame(0, (int) $this->db->fetchOne("SELECT COUNT(*) FROM alerts WHERE type = 'cash_gap'"));
    }

    public function testFinanceExtendsAPlanAndSeesSubscriptionsAndPayments(): void
    {
        [$token, $owner, $device, $shop] = $this->owner();
        $session = Ids::new();
        $this->push($token, $device, [$this->event($device, $shop, $owner, 'cash_session.opened', ['session_id' => $session, 'opening_float' => 0], $session)]);
        $sale = Ids::new();
        $this->db->insert('sales', ['id' => $sale, 'shop_id' => $shop, 'session_id' => $session, 'device_id' => $device, 'user_id' => $owner,
            'ticket_no' => 'C01-000001', 'subtotal' => 4500, 'total' => 4500, 'status' => 'validated', 'occurred_at' => gmdate('Y-m-d\TH:i:s.000\Z')]);
        $this->db->insert('payments', ['id' => Ids::new(), 'sale_id' => $sale, 'method' => 'mobile_money', 'amount' => 4500, 'status' => 'confirmed', 'operator_ref' => 'SG-1']);

        $this->activate('fanny@trugroup.cm', 'Fanny', 'finance');
        $this->client->request('GET', '/admin/paiements');
        self::assertResponseIsSuccessful();
        self::assertSelectorTextContains('table', 'C01-000001');
        self::assertSelectorTextContains('table', 'Confirmé');

        $this->post("/admin/commercants/$shop/prolonger", ['plan' => 'standard', 'days' => '30', 'reason' => '']);
        self::assertSame('basique', $this->db->fetchOne('SELECT plan_code FROM shops'), 'motif obligatoire');
        $this->post("/admin/commercants/$shop/prolonger", ['plan' => 'standard', 'days' => '30', 'reason' => 'Paiement reçu hors Kolo']);
        $expires = (string) $this->db->fetchOne('SELECT plan_expires_at FROM shops');
        self::assertSame('standard', $this->db->fetchOne('SELECT plan_code FROM shops'));
        self::assertEqualsWithDelta(time() + 30 * 86400, strtotime($expires), 120);
        $this->post("/admin/commercants/$shop/prolonger", ['plan' => 'standard', 'days' => '30', 'reason' => 'Mois suivant']);
        self::assertEqualsWithDelta(time() + 60 * 86400, strtotime((string) $this->db->fetchOne('SELECT plan_expires_at FROM shops')), 120, 'ajouté à l’échéance en cours');

        $this->db->update('shops', ['plan_expires_at' => '2026-01-01T00:00:00.000Z'], ['id' => $shop]);
        $this->client->request('GET', '/admin/abonnements');
        self::assertResponseIsSuccessful();
        self::assertSelectorTextContains('table', 'dépassée');

        $this->post("/admin/commercants/$shop/suspendre", ['reason' => 'Finance ne suspend pas']);
        self::assertResponseStatusCodeSame(403);
    }

    public function testSupportTransfersOwnershipAndExportsSalesWithoutCustomerData(): void
    {
        [$token, $owner, $device, $shop, $customer] = $this->owner();
        $bob = Ids::new();
        $this->push($token, $device, [$this->event($device, $shop, $owner, 'membership.created', [
            'membership_id' => Ids::new(), 'user_id' => $bob, 'user_name' => 'Bob', 'user_msisdn' => '+237670000002', 'role' => 'manager',
        ])]);
        $session = Ids::new();
        $this->push($token, $device, [$this->event($device, $shop, $owner, 'cash_session.opened', ['session_id' => $session, 'opening_float' => 0], $session)]);
        $sale = Ids::new();
        $this->db->insert('sales', ['id' => $sale, 'shop_id' => $shop, 'session_id' => $session, 'device_id' => $device, 'user_id' => $owner, 'customer_id' => $customer,
            'ticket_no' => 'C01-000007', 'subtotal' => 1200, 'total' => 1200, 'status' => 'validated', 'occurred_at' => gmdate('Y-m-d\TH:i:s.000\Z')]);
        $this->db->insert('payments', ['id' => Ids::new(), 'sale_id' => $sale, 'method' => 'cash', 'amount' => 1200, 'status' => 'confirmed']);

        $this->activate('aline@trugroup.cm', 'Aline', 'support');
        $this->post("/admin/commercants/$shop/transferer", ['user_id' => $bob, 'reason' => 'Litige sur le numéro du propriétaire']);
        self::assertSame($bob, $this->db->fetchOne('SELECT owner_id FROM shops'));
        self::assertSame('owner', $this->db->fetchOne('SELECT role FROM memberships WHERE user_id = ?', [$bob]));
        self::assertSame('manager', $this->db->fetchOne('SELECT role FROM memberships WHERE user_id = ?', [$owner]));
        $this->post("/admin/commercants/$shop/transferer", ['user_id' => $bob, 'reason' => 'Déjà propriétaire']);
        self::assertSame($bob, $this->db->fetchOne('SELECT owner_id FROM shops'), 'un propriétaire ne se transfère pas à lui-même');

        $this->client->request('GET', '/admin');
        $csrf = $this->client->getCrawler()->filter('input[name=_csrf]')->attr('value');
        ob_start();
        $this->client->request('POST', "/admin/commercants/$shop/export", ['_csrf' => $csrf]);
        $csv = ob_get_clean().$this->client->getInternalResponse()->getContent();
        self::assertResponseIsSuccessful();
        self::assertStringContainsString('text/csv', (string) $this->client->getResponse()->headers->get('Content-Type'));
        self::assertStringContainsString('C01-000007', $csv);
        self::assertStringContainsString('cash:1200', $csv);
        self::assertStringNotContainsString('Client', $csv, 'aucune donnée client');
        self::assertSame(['ownership_transferred', 'tax_export'], $this->db->fetchFirstColumn("SELECT action FROM admin_audit_entries WHERE target_type = 'shop' ORDER BY id"));
    }

    public function testCampaignNeedsConfirmationThenReachesOwnersWithAnEmail(): void
    {
        $this->owner();
        $this->owner('ben@example.cm', '+237690000009');
        $this->activate('aline@trugroup.cm', 'Aline', 'support');
        $this->client->request('GET', '/admin/communication');
        self::assertSelectorTextContains('select', 'Tous les propriétaires (2)');
        $this->post('/admin/communication', ['segment' => 'all', 'subject' => 'Nouveauté Kolo', 'body' => 'La version 1.2.3 est disponible.']);
        self::assertSelectorTextContains('.error', 'Cochez la case');
        self::assertSame(0, (int) $this->db->fetchOne("SELECT COUNT(*) FROM outgoing_mails WHERE template = 'campaign'"));
        $this->post('/admin/communication', ['segment' => 'all', 'subject' => 'Nouveauté Kolo', 'body' => 'La version 1.2.3 est disponible.', 'confirm' => 'envoyer']);
        self::assertSame(2, (int) $this->db->fetchOne("SELECT COUNT(*) FROM outgoing_mails WHERE template = 'campaign' AND status = 'sent'"));
        self::assertSame(2, (int) $this->db->fetchOne('SELECT recipients FROM campaigns'));
        $this->client->request('GET', '/admin/communication');
        self::assertSelectorTextContains('table', 'Nouveauté Kolo');
    }
}
