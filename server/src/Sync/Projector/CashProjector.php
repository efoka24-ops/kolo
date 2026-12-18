<?php

namespace App\Sync\Projector;

use App\Support\Rules;
use App\Sync\EventContext;
use App\Sync\RejectEvent;

/** Sessions de caisse et mouvements d'espèces (FR-015 à FR-019). Le serveur recalcule, il n'accuse pas. */
final class CashProjector extends BaseProjector
{
    protected const TYPES = ['cash_session.opened', 'cash_movement.recorded', 'cash_session.closed'];

    public function project(EventContext $e): int
    {
        return match ($e->type) {
            'cash_session.opened' => $this->open($e),
            'cash_movement.recorded' => $this->movement($e),
            default => $this->close($e),
        };
    }

    private function open(EventContext $e): int
    {
        $id = $this->uuid($e, 'session_id');
        $this->guardForeign('cash_sessions', $id, $e->shopId);
        if (false !== $this->ownRow('cash_sessions', $id, $e->shopId)) {
            throw new RejectEvent('Session déjà ouverte.');
        }
        $float = $this->amount($e->get('opening_float'), 'opening_float');
        $alerts = 0;
        $other = $this->db->fetchOne(
            "SELECT id FROM cash_sessions WHERE shop_id = ? AND user_id = ? AND status = 'open'",
            [$e->shopId, $e->userId]
        );
        if (false !== $other) {
            $this->alerts->raise($e->shopId, 'double_session', 'Deux caisses ouvertes en même temps pour la même personne (deux téléphones hors ligne). À vérifier à la clôture.', $id, 'manager', false);
            ++$alerts;
        }
        $this->db->insert('cash_sessions', [
            'id' => $id, 'shop_id' => $e->shopId, 'user_id' => $e->userId, 'device_id' => $e->deviceId,
            'opening_float' => $float, 'opened_at' => $e->occurredAt, 'status' => 'open', 'gap_confirmed' => false,
        ], ['gap_confirmed' => 'boolean']);
        $this->changes->snapshot($e->shopId, 'cash_session', 'cash_sessions', $id);

        return $alerts;
    }

    private function movement(EventContext $e): int
    {
        $id = $this->uuid($e, 'movement_id');
        $this->guardForeign('cash_movements', $id, $e->shopId);
        $sessionId = $this->uuid($e, 'session_id', false) ?? $e->sessionId;
        $session = null === $sessionId ? false : $this->ownRow('cash_sessions', $sessionId, $e->shopId);
        if (false === $session) {
            throw new RejectEvent('Session de caisse inconnue.');
        }
        $type = $e->get('type');
        if (!in_array($type, ['in', 'out'], true)) {
            throw new RejectEvent('Type de mouvement inconnu (in ou out).');
        }
        $amount = $this->amount($e->get('amount'), 'amount');
        if (0 === $amount) {
            throw new RejectEvent('Montant nul.');
        }
        $this->db->insert('cash_movements', [
            'id' => $id, 'shop_id' => $e->shopId, 'session_id' => $sessionId, 'type' => $type,
            'reason' => $this->text($e, 'reason', 24), 'label' => $this->text($e, 'label', 255, false),
            'amount' => $amount, 'user_id' => $e->userId, 'occurred_at' => $e->occurredAt,
        ]);

        return 0;
    }

    private function close(EventContext $e): int
    {
        $id = $this->uuid($e, 'session_id');
        $session = $this->ownRow('cash_sessions', $id, $e->shopId);
        if (false === $session) {
            throw new RejectEvent('Session de caisse inconnue.');
        }
        if ('open' !== $session['status']) {
            throw new RejectEvent('Session déjà clôturée.');
        }
        $counted = $this->amount($e->get('counted'), 'counted');
        $phoneTheoretical = $this->amount($e->get('theoretical'), 'theoretical');
        $gap = $this->amount($e->get('gap'), 'gap', true);
        $theoretical = $this->theoretical($id, (int) $session['opening_float']);

        $alerts = 0;
        if ($theoretical !== $phoneTheoretical) {
            $this->alerts->raise($e->shopId, 'session_divergence', sprintf(
                'Clôture de caisse : le téléphone attendait %s F, le serveur compte %s F. Une opération n\'est peut-être pas encore synchronisée.',
                number_format($phoneTheoretical, 0, ',', ' '), number_format($theoretical, 0, ',', ' ')
            ), $id, 'manager', false);
            ++$alerts;
        }
        if (abs($gap) > Rules::value($this->db, 'cash_gap_alert_fcfa')) {
            $this->alerts->raise($e->shopId, 'cash_gap', sprintf(
                'Écart de caisse de %s%s F à la clôture. À vérifier avec la personne concernée.',
                $gap > 0 ? '+' : '', number_format($gap, 0, ',', ' ')
            ), $id, 'manager', true);
            ++$alerts;
        }
        $this->db->update('cash_sessions', [
            'closed_at' => $e->occurredAt, 'counted' => $counted, 'theoretical' => $theoretical,
            'gap' => $counted - $theoretical, 'gap_confirmed' => (bool) $e->get('gap_confirmed', false), 'status' => 'closed',
        ], ['id' => $id], ['gap_confirmed' => 'boolean']);
        $this->changes->snapshot($e->shopId, 'cash_session', 'cash_sessions', $id);

        return $alerts;
    }

    /** Fond de caisse + espèces encaissées + entrées − sorties. Une vente annulée est compensée par sa vente inverse (montants négatifs). */
    private function theoretical(string $sessionId, int $float): int
    {
        $cash = (int) $this->db->fetchOne(
            "SELECT COALESCE(SUM(p.amount), 0) FROM payments p JOIN sales s ON s.id = p.sale_id
             WHERE s.session_id = ? AND p.method = 'cash'",
            [$sessionId]
        );
        $in = (int) $this->db->fetchOne("SELECT COALESCE(SUM(amount), 0) FROM cash_movements WHERE session_id = ? AND type = 'in'", [$sessionId]);
        $out = (int) $this->db->fetchOne("SELECT COALESCE(SUM(amount), 0) FROM cash_movements WHERE session_id = ? AND type = 'out'", [$sessionId]);

        return $float + $cash + $in - $out;
    }
}
