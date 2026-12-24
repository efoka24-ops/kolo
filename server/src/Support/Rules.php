<?php

namespace App\Support;

use Doctrine\DBAL\Connection;

/**
 * Règles et seuils réglables depuis le back-office (« Configuration · Règles et seuils »).
 * Sans réglage enregistré, la valeur de la spécification s'applique.
 */
final class Rules
{
    /** nom => [défaut, minimum, maximum, libellé, aide] */
    public const ALL = [
        'cancel_ratio_percent' => [10, 1, 100, 'Seuil d’alerte d’annulation (%)', 'Alerte au gérant quand un caissier annule plus de ce pourcentage de ses ventes du jour.'],
        'cash_gap_alert_fcfa' => [0, 0, 1000000, 'Écart de caisse toléré (F)', 'Alerte à la clôture au-delà de cet écart, en plus ou en moins. 0 : tout écart est signalé.'],
        'stale_sync_hours' => [24, 1, 720, 'Délai sans synchro jugé anormal (heures)', 'Au-delà, un téléphone compte comme « sans synchro » dans la vue d’ensemble.'],
        'pin_alert_every' => [10, 3, 100, 'Alerte PIN tous les N échecs', 'Le propriétaire reçoit un e-mail à chaque multiple de ce nombre d’échecs de PIN cumulés.'],
        'grace_days' => [90, 0, 366, 'Délai de grâce après l’échéance (jours)', 'Le commerce reste « En retard » et continue de vendre pendant ce délai ; la caisse est bloquée le lendemain. 0 : blocage dès le lendemain de l’échéance.'],
        'trial_days' => [90, 1, 366, 'Durée de l’essai gratuit (jours)', 'S’applique aux commerces créés après le changement ; les essais en cours ne bougent pas.'],
    ];

    public static function value(Connection $db, string $name): int
    {
        $rule = self::ALL[$name] ?? throw new \InvalidArgumentException("Règle inconnue : $name");
        $v = $db->fetchOne('SELECT value FROM settings WHERE name = ?', [$name]);

        return false === $v ? $rule[0] : max($rule[1], min($rule[2], (int) $v));
    }
}
