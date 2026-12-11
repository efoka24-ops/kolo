<?php

namespace App\Sync\Projector;

use App\Http\ApiException;
use App\Http\Json;
use App\Support\Clock;
use App\Sync\EventContext;
use App\Sync\RejectEvent;

/** Équipe du commerce (US7). Réservé au propriétaire, contrôlé par RoleMatrix et EventIngestor. */
final class MembershipProjector extends BaseProjector
{
    protected const TYPES = ['membership.created', 'membership.disabled', 'membership.enabled'];

    public function project(EventContext $e): int
    {
        $id = $this->uuid($e, 'membership_id');
        $this->guardForeign('memberships', $id, $e->shopId);
        match ($e->type) {
            'membership.created' => $this->create($e, $id),
            'membership.disabled' => $this->setStatus($e, $id, 'disabled'),
            default => $this->setStatus($e, $id, 'active'),
        };
        $this->changes->membership($e->shopId, $id);

        return 0;
    }

    private function create(EventContext $e, string $id): void
    {
        if (false !== $this->ownRow('memberships', $id, $e->shopId)) {
            throw new RejectEvent('Ce membre existe déjà.');
        }
        $userId = $this->uuid($e, 'user_id');
        $name = $this->text($e, 'user_name', 120);
        $role = $e->get('role');
        if (!in_array($role, ['manager', 'cashier'], true)) {
            throw new RejectEvent('Rôle inconnu (gérant ou caissier).');
        }
        try {
            $msisdn = Json::msisdn($e->payload, 'user_msisdn');
            $email = Json::email($e->payload, 'user_email', false);
        } catch (ApiException $x) {
            throw new RejectEvent($x->getMessage());
        }
        // Jamais de rattachement d'un compte existant : le code d'activation, remis au propriétaire,
        // lui donnerait accès au compte d'une autre personne et à son commerce.
        if (false !== $this->db->fetchOne('SELECT 1 FROM users WHERE id = ? OR msisdn = ?', [$userId, $msisdn])) {
            throw new RejectEvent('Ce numéro a déjà un compte Kolo. Utilise un autre numéro.');
        }
        if (null !== $email && false !== $this->db->fetchOne('SELECT 1 FROM users WHERE email = ?', [$email])) {
            throw new RejectEvent('Cet e-mail a déjà un compte Kolo.');
        }
        if ('cashier' === $role) {
            $this->checkCashierLimit($e->shopId);
        }
        $now = Clock::now();
        $this->db->insert('users', [
            'id' => $userId, 'email' => $email, 'msisdn' => $msisdn, 'name' => $name, 'status' => 'active',
            'locale' => $this->db->fetchOne('SELECT locale FROM shops WHERE id = ?', [$e->shopId]), 'created_at' => $now,
        ]);
        $this->db->insert('memberships', [
            'id' => $id, 'user_id' => $userId, 'shop_id' => $e->shopId, 'role' => $role,
            'can_cancel_sales' => true === $e->get('can_cancel_sales'), 'status' => 'active', 'created_at' => $now,
        ], ['can_cancel_sales' => 'boolean']);
    }

    private function setStatus(EventContext $e, string $id, string $status): void
    {
        $m = $this->ownRow('memberships', $id, $e->shopId);
        if (false === $m) {
            throw new RejectEvent('Membre inconnu.');
        }
        if ('owner' === $m['role']) {
            throw new RejectEvent('Le propriétaire ne peut pas être désactivé.');
        }
        if ($m['status'] === $status) {
            return;
        }
        if ('active' === $status && 'cashier' === $m['role']) {
            $this->checkCashierLimit($e->shopId);
        }
        $this->db->update('memberships', ['status' => $status, 'updated_at' => Clock::now()], ['id' => $id]);
        if ('disabled' === $status) {
            // Ses téléphones devront être réactivés avec un nouveau code.
            $this->db->executeStatement('UPDATE api_tokens SET revoked_at = ? WHERE user_id = ? AND revoked_at IS NULL', [Clock::now(), $m['user_id']]);
        }
    }

    private function checkCashierLimit(string $shopId): void
    {
        $max = $this->db->fetchOne('SELECT p.max_cashiers FROM shops s JOIN plans p ON p.code = s.plan_code WHERE s.id = ?', [$shopId]);
        if (false === $max || null === $max) {
            return;
        }
        $n = (int) $this->db->fetchOne("SELECT COUNT(*) FROM memberships WHERE shop_id = ? AND role = 'cashier' AND status = 'active'", [$shopId]);
        if ($n >= (int) $max) {
            throw new RejectEvent(sprintf('Ton palier permet %d caissier actif. Passe au palier supérieur pour en ajouter.', (int) $max));
        }
    }
}
