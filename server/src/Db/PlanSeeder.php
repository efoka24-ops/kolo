<?php

namespace App\Db;

use Doctrine\DBAL\Connection;

/**
 * Tailles de boutique et tarif mensuel de référence (spec 002, « Plans et tarifs »).
 * Elles remplacent les anciens paliers Basique, Standard et Premium : plus aucune limite
 * fonctionnelle, seul le montant change. Les tarifs déjà modifiés au back-office ne sont jamais écrasés.
 */
final class PlanSeeder
{
    public const DEFAULT_SIZE = 'petite';

    public const SIZES = [
        ['code' => 'petite', 'name' => 'Petite boutique', 'price_fcfa' => 3000, 'sort' => 1],
        ['code' => 'moyenne', 'name' => 'Moyenne boutique', 'price_fcfa' => 5000, 'sort' => 2],
        ['code' => 'grande', 'name' => 'Grande boutique', 'price_fcfa' => 10000, 'sort' => 3],
    ];

    public const RETIRED = ['basique', 'standard', 'premium'];

    public function __construct(private readonly Connection $db)
    {
    }

    public function seed(): int
    {
        $added = 0;
        foreach (self::SIZES as $size) {
            if (false === $this->db->fetchOne('SELECT code FROM plans WHERE code = ?', [$size['code']])) {
                $this->db->insert('plans', $size + [
                    'max_shops' => null, 'max_products' => null, 'max_cashiers' => null,
                    'report_level' => 'full', 'pdf_reports' => true, 'active' => true,
                ], ['pdf_reports' => 'boolean', 'active' => 'boolean']);
                ++$added;
            }
        }
        $in = implode(',', array_fill(0, count(self::RETIRED), '?'));
        $this->db->executeStatement("UPDATE plans SET active = ? WHERE code IN ($in)", [false, ...self::RETIRED], [\Doctrine\DBAL\ParameterType::BOOLEAN]);
        $this->db->executeStatement("UPDATE shops SET plan_code = ? WHERE plan_code IN ($in)", [self::DEFAULT_SIZE, ...self::RETIRED]);

        return $added;
    }

    /** @return list<array{code: string, name: string, price_fcfa: int|null}> */
    public static function activeSizes(Connection $db): array
    {
        return $db->fetchAllAssociative('SELECT code, name, price_fcfa FROM plans WHERE active = ? ORDER BY sort', [true], ['boolean']);
    }
}
