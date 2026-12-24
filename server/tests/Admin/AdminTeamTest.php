<?php

namespace App\Tests\Admin;

use App\Admin\AdminInvitations;
use App\Support\Clock;
use App\Support\Ids;

/** Gestion des agents du back-office : rôle, invitation, réinitialisation, dernier Super admin, rôle Commercial. */
final class AdminTeamTest extends AdminTestCase
{
    private function agent(string $email, string $role, string $status = 'active'): string
    {
        $id = Ids::new();
        $this->db->insert('admin_users', ['id' => $id, 'email' => $email, 'name' => ucfirst(strtok($email, '@')), 'role' => $role, 'status' => $status,
            'password_hash' => 'active' === $status ? password_hash('x', PASSWORD_DEFAULT) : null, 'totp_secret' => 'active' === $status ? 'JBSWY3DPEHPK3PXP' : null, 'created_at' => Clock::now()]);

        return $id;
    }

    public function testSuperAdminManagesAgents(): void
    {
        $this->activate('emma@trugroup.cm', 'Emma', 'super_admin');
        $me = $this->db->fetchOne("SELECT id FROM admin_users WHERE email = 'emma@trugroup.cm'");
        $carl = $this->agent('carl@trugroup.cm', 'finance');

        $this->client->request('GET', '/admin/equipe');
        self::assertSelectorTextContains('body', 'Ce que fait chaque rôle');
        self::assertSelectorTextContains('body', 'N’encaisse pas');

        $this->post('/admin/equipe', ['action' => 'role', 'id' => $carl, 'role' => 'commercial']);
        self::assertSame('commercial', $this->db->fetchOne('SELECT role FROM admin_users WHERE id = ?', [$carl]));
        self::assertSame('finance → commercial', $this->db->fetchOne("SELECT details FROM admin_audit_entries WHERE action = 'agent_role_changed'"));

        $this->post('/admin/equipe', ['action' => 'role', 'id' => $me, 'role' => 'read_only']);
        self::assertSame('super_admin', $this->db->fetchOne('SELECT role FROM admin_users WHERE id = ?', [$me]), 'jamais sur soi-même');
        self::assertSelectorTextContains('.error', 'propre compte');
        $this->post('/admin/equipe', ['action' => 'disable', 'id' => $me]);
        self::assertSame('active', $this->db->fetchOne('SELECT status FROM admin_users WHERE id = ?', [$me]));

        $this->post('/admin/equipe', ['action' => 'reset', 'id' => $carl]);
        $row = $this->db->fetchAssociative('SELECT status, password_hash, totp_secret FROM admin_users WHERE id = ?', [$carl]);
        self::assertSame(['status' => 'invited', 'password_hash' => null, 'totp_secret' => null], $row);
        self::assertSame(1, (int) $this->db->fetchOne('SELECT COUNT(*) FROM admin_invitations WHERE admin_id = ?', [$carl]));

        $old = $this->db->fetchOne('SELECT token_hash FROM admin_invitations WHERE admin_id = ?', [$carl]);
        $this->post('/admin/equipe', ['action' => 'resend', 'id' => $carl]);
        self::assertNotSame($old, $this->db->fetchOne('SELECT token_hash FROM admin_invitations WHERE admin_id = ?', [$carl]), 'l’ancien lien ne marche plus');
        self::assertSame(1, (int) $this->db->fetchOne('SELECT COUNT(*) FROM admin_invitations WHERE admin_id = ?', [$carl]));

        $this->post('/admin/equipe', ['action' => 'cancel', 'id' => $carl]);
        self::assertFalse($this->db->fetchOne('SELECT id FROM admin_users WHERE id = ?', [$carl]));
        self::assertSame(0, (int) $this->db->fetchOne('SELECT COUNT(*) FROM admin_invitations WHERE admin_id = ?', [$carl]));

        // Un autre Super admin peut être désactivé tant qu'il en reste un actif.
        $bob = $this->agent('bob@trugroup.cm', 'super_admin');
        $this->post('/admin/equipe', ['action' => 'disable', 'id' => $bob]);
        self::assertSame('disabled', $this->db->fetchOne('SELECT status FROM admin_users WHERE id = ?', [$bob]));
    }

    public function testResetAgentIsLoggedOutAndCanActivateAgain(): void
    {
        $this->activate('carl@trugroup.cm', 'Carl', 'finance');
        $this->client->request('GET', '/admin');
        self::assertResponseIsSuccessful();
        $carl = $this->db->fetchOne("SELECT id FROM admin_users WHERE email = 'carl@trugroup.cm'");
        $this->db->update('admin_users', ['status' => 'invited', 'password_hash' => null, 'totp_secret' => null], ['id' => $carl]);
        $this->client->request('GET', '/admin');
        self::assertResponseRedirects('/admin/connexion');
        $this->activate('carl@trugroup.cm', 'Carl', 'finance');
        self::assertSame('active', $this->db->fetchOne('SELECT status FROM admin_users WHERE id = ?', [$carl]));
    }

    public function testCommercialSetsSizeButNeverCashes(): void
    {
        [, , , $shop] = $this->owner();
        $this->activate('cora@trugroup.cm', 'Cora', 'commercial');
        $this->client->request('GET', '/admin/abonnements');
        self::assertResponseIsSuccessful();
        $this->client->request('GET', '/admin/commercants/'.$shop);
        self::assertSelectorTextContains('body', 'Enregistrer la taille et le montant');
        self::assertSelectorTextNotContains('body', 'Enregistrer le paiement');

        $this->post('/admin/commercants/'.$shop.'/taille', ['size' => 'moyenne', 'fee' => '']);
        self::assertSame('moyenne', $this->db->fetchOne('SELECT plan_code FROM shops WHERE id = ?', [$shop]));
        $this->post('/admin/commercants/'.$shop.'/paiement', ['months' => '1', 'method' => 'cash']);
        self::assertResponseStatusCodeSame(403);
        $this->post('/admin/commercants/'.$shop.'/prolonger', ['days' => '30', 'reason' => 'geste commercial']);
        self::assertResponseStatusCodeSame(403);
        $this->post('/admin/commercants/'.$shop.'/suspendre', ['reason' => 'test de suspension']);
        self::assertResponseStatusCodeSame(403);
        $this->client->request('GET', '/admin/equipe');
        self::assertResponseStatusCodeSame(403);
    }
}
