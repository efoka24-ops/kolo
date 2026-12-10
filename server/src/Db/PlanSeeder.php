<?php

namespace App\Db;

use Doctrine\DBAL\Connection;

/**
 * Paliers d'abonnement (maquettes « Plans et tarifs »). Un plan sans prix n'est pas publié
 * sur le site. Les valeurs déjà modifiées par le back-office ne sont jamais écrasées.
 */
final class PlanSeeder
{
    public const PLANS = [
        ['code' => 'basique', 'name' => 'Basique', 'price_fcfa' => 0, 'max_shops' => 1, 'max_products' => 50, 'max_cashiers' => 1, 'report_level' => 'basic', 'pdf_reports' => false, 'sort' => 1],
        ['code' => 'standard', 'name' => 'Standard', 'price_fcfa' => 5000, 'max_shops' => 1, 'max_products' => 500, 'max_cashiers' => null, 'report_level' => 'advanced', 'pdf_reports' => true, 'sort' => 2],
        ['code' => 'premium', 'name' => 'Premium', 'price_fcfa' => null, 'max_shops' => null, 'max_products' => null, 'max_cashiers' => null, 'report_level' => 'multi', 'pdf_reports' => true, 'sort' => 3],
    ];

    public function __construct(private readonly Connection $db)
    {
    }

    public function seed(): int
    {
        $added = 0;
        foreach (self::PLANS as $plan) {
            if (false === $this->db->fetchOne('SELECT code FROM plans WHERE code = ?', [$plan['code']])) {
                $this->db->insert('plans', $plan + ['active' => true], ['pdf_reports' => 'boolean', 'active' => 'boolean']);
                ++$added;
            }
        }

        return $added;
    }
}
