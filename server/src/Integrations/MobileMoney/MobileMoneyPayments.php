<?php

namespace App\Integrations\MobileMoney;

use App\Http\ApiException;
use App\Support\Clock;
use App\Sync\Alerts;
use App\Sync\ChangeLog;
use Doctrine\DBAL\Connection;

/**
 * Cycle de vie d'un paiement mobile money (US16, FR-029) :
 * pending → confirmed | failed | expired. Une confirmation qui arrive après l'expiration est gardée
 * (l'argent est chez le commerçant) et signalée : c'est le cas du double encaissement à rembourser.
 */
final class MobileMoneyPayments
{
    /** Au-delà, une demande toujours en attente est expirée : le caissier relance ou bascule en espèces. */
    public const EXPIRY_SECONDS = 180;

    public function __construct(
        private readonly Connection $db,
        private readonly MobileMoneyGateway $gateway,
        private readonly Alerts $alerts,
        private readonly ChangeLog $changes,
        private readonly bool $mobileMoneyEnabled,
    ) {
    }

    public function available(): bool
    {
        return $this->mobileMoneyEnabled && $this->gateway->isConfigured();
    }

    /** @return array<string, mixed> */
    public function request(string $shopId, string $deviceId, string $userId, string $paymentId, string $saleId, string $msisdn, int $amount): array
    {
        $existing = $this->db->fetchAssociative('SELECT * FROM mobile_money_payments WHERE id = ?', [$paymentId]);
        if (false !== $existing) {
            if ($existing['shop_id'] !== $shopId) {
                throw new ApiException(409, 'payment_exists', 'Identifiant de paiement déjà utilisé.');
            }

            return $this->refresh($existing); // relance idempotente : pas de second USSD push
        }
        if (!$this->available()) {
            throw new ApiException(503, 'mobile_money_unavailable', 'TRU GROUP Money n’est pas disponible pour le moment. Encaisse en espèces ou à crédit.');
        }
        $now = Clock::now();
        $this->db->insert('mobile_money_payments', [
            'id' => $paymentId, 'shop_id' => $shopId, 'device_id' => $deviceId, 'user_id' => $userId, 'sale_id' => $saleId,
            'msisdn' => $msisdn, 'amount' => $amount, 'status' => 'pending', 'late' => false, 'created_at' => $now, 'updated_at' => $now,
        ], ['late' => 'boolean']);
        $shop = (string) $this->db->fetchOne('SELECT name FROM shops WHERE id = ?', [$shopId]);
        $r = $this->gateway->requestPayment($paymentId, $msisdn, $amount, 'Achat '.$shop);
        $set = ['transaction_id' => $r->transactionId, 'message' => null === $r->message ? null : mb_substr($r->message, 0, 255), 'updated_at' => Clock::now()];
        if (GatewayResult::FAILED === $r->state) {
            $set['status'] = 'failed';
        } elseif (GatewayResult::CONFIRMED === $r->state) {
            $set['status'] = 'confirmed';
            $set['operator_ref'] = $r->operatorRef;
        }
        $this->db->update('mobile_money_payments', $set, ['id' => $paymentId]);
        $this->changed($shopId, $paymentId);

        return $this->get($paymentId);
    }

    /** @return array<string, mixed> */
    public function get(string $paymentId): array
    {
        return $this->db->fetchAssociative('SELECT * FROM mobile_money_payments WHERE id = ?', [$paymentId]) ?: throw new ApiException(404, 'not_found', 'Paiement inconnu.');
    }

    /** Interroge la passerelle si le paiement est en attente ; l'expire passé le délai. @return array<string, mixed> */
    public function refresh(array $p): array
    {
        if ('pending' !== $p['status']) {
            return $p;
        }
        if (null !== $p['transaction_id']) {
            $r = $this->gateway->status($p['transaction_id']);
            if (GatewayResult::CONFIRMED === $r->state || GatewayResult::FAILED === $r->state) {
                $this->settle($p, $r->state, $r->operatorRef, $r->message);

                return $this->get($p['id']);
            }
        }
        if ($p['created_at'] < Clock::inSeconds(-self::EXPIRY_SECONDS)) {
            $this->db->update('mobile_money_payments', ['status' => 'expired', 'updated_at' => Clock::now()], ['id' => $p['id']]);
            $this->changed($p['shop_id'], $p['id']);
        }

        return $this->get($p['id']);
    }

    /**
     * Réponse de l'opérateur (statut interrogé ou webhook). Le statut n'avance que depuis l'attente ou
     * l'expiration : un webhook rejoué est sans effet. Renvoie vrai si quelque chose a changé.
     */
    public function settle(array $p, string $state, ?string $operatorRef, ?string $message = null): bool
    {
        if (!in_array($p['status'], ['pending', 'expired'], true) || !in_array($state, [GatewayResult::CONFIRMED, GatewayResult::FAILED], true)) {
            return false;
        }
        if ('expired' === $p['status'] && GatewayResult::FAILED === $state) {
            return false; // déjà perdu pour la vente : rien à signaler
        }
        $late = 'expired' === $p['status'];
        $this->db->update('mobile_money_payments', [
            'status' => GatewayResult::CONFIRMED === $state ? 'confirmed' : 'failed',
            'operator_ref' => $operatorRef ?? $p['operator_ref'],
            'message' => null === $message ? $p['message'] : mb_substr($message, 0, 255),
            'late' => $late, 'updated_at' => Clock::now(),
        ], ['id' => $p['id']], ['late' => 'boolean']);
        if ($late) {
            $this->alerts->raise($p['shop_id'], 'late_mobile_money', sprintf(
                'Paiement TRU GROUP Money de %s F confirmé après expiration (réf. %s). Si la vente a été encaissée autrement, rembourser le client.',
                number_format((int) $p['amount'], 0, ',', ' '), $operatorRef ?? $p['transaction_id'] ?? '—'
            ), $p['id'], 'manager', true);
        }
        $this->changed($p['shop_id'], $p['id']);

        return true;
    }

    /**
     * Vente annulée payée en mobile money (FR-031) : remboursement demandé à la passerelle si elle le
     * propose, sinon « à rembourser » à la main, avec une alerte au gérant. Renvoie le statut retenu.
     */
    public function refundCancelled(string $shopId, string $paymentId, int $amount, ?string $operatorRef, string $ticketNo): string
    {
        $p = $this->db->fetchAssociative('SELECT * FROM mobile_money_payments WHERE id = ? AND shop_id = ?', [$paymentId, $shopId]);
        $r = false !== $p && null !== $p['transaction_id'] && 'confirmed' === $p['status'] ? $this->gateway->refund($p['transaction_id'], $amount) : null;
        $status = match (true) {
            null === $r => 'refund_due',
            GatewayResult::CONFIRMED === $r->state => 'refunded',
            GatewayResult::FAILED === $r->state => 'refund_failed',
            default => 'refund_pending',
        };
        if (false !== $p) {
            $this->db->update('mobile_money_payments', ['status' => $status, 'updated_at' => Clock::now()], ['id' => $paymentId]);
            $this->changed($shopId, $paymentId);
        }
        if ('refunded' !== $status) {
            $this->alerts->raise($shopId, 'mobile_money_refund', sprintf(
                'Vente %s annulée : %s F payés en TRU GROUP Money (réf. %s) %s.',
                $ticketNo, number_format($amount, 0, ',', ' '), $operatorRef ?? '—',
                'refund_pending' === $status ? 'en cours de remboursement' : 'à rembourser au client'
            ), $paymentId, 'manager', true);
        }

        return $status;
    }

    /** @return array{payment_id: string, status: string, operator_ref: ?string, message: ?string, late: bool} */
    public static function view(array $p): array
    {
        return [
            'payment_id' => $p['id'], 'status' => $p['status'], 'operator_ref' => $p['operator_ref'] ?? $p['transaction_id'],
            'message' => $p['message'], 'late' => (bool) $p['late'],
        ];
    }

    /** Événement payment.* redescendu aux téléphones du commerce (sans le numéro du client). */
    private function changed(string $shopId, string $paymentId): void
    {
        $p = $this->get($paymentId);
        $this->changes->record($shopId, 'payment', $paymentId, self::view($p) + ['sale_id' => $p['sale_id'], 'amount' => (int) $p['amount']]);
    }
}
