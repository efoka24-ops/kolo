<?php

namespace App\Sync;

use App\Support\Ids;
use Doctrine\DBAL\Connection;

/**
 * Points de fidélité (US15, FR-042) : 1 point par tranche de fcfa_per_point FCFA payés, arrondi à
 * l'inférieur, jamais pour le « Client divers ». Le téléphone fait le même calcul hors ligne.
 */
final class Loyalty
{
    public const DEFAULTS = ['fcfa_per_point' => 100, 'redeem_points' => 100, 'redeem_value' => 500];

    /** @return array{fcfa_per_point: int, redeem_points: int, redeem_value: int} */
    public static function settings(Connection $db, string $shopId): array
    {
        $row = $db->fetchAssociative('SELECT fcfa_per_point, redeem_points, redeem_value FROM loyalty_settings WHERE id = ?', [$shopId]);

        return false === $row ? self::DEFAULTS : array_map('intval', $row);
    }

    public static function pointsFor(int $total, int $fcfaPerPoint): int
    {
        return $total <= 0 || $fcfaPerPoint <= 0 ? 0 : intdiv($total, $fcfaPerPoint);
    }

    /** Ajoute un mouvement et met à jour le solde ; renvoie le nouveau solde. */
    public static function move(Connection $db, string $shopId, string $customerId, ?string $saleId, string $type, int $points, string $at): int
    {
        $db->insert('loyalty_movements', [
            'id' => Ids::new(), 'shop_id' => $shopId, 'customer_id' => $customerId, 'sale_id' => $saleId,
            'type' => $type, 'points' => $points, 'occurred_at' => $at,
        ]);
        $balance = (int) $db->fetchOne('SELECT points FROM customers WHERE id = ?', [$customerId]) + $points;
        $db->update('customers', ['points' => $balance, 'updated_at' => $at], ['id' => $customerId]);

        return $balance;
    }
}
