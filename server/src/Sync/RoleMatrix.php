<?php

namespace App\Sync;

/** Matrice des droits (spec, annexe A), appliquée aussi côté serveur (FR-009, constitution V). */
final class RoleMatrix
{
    private const ALL = ['owner', 'manager', 'cashier'];
    private const MANAGERS = ['owner', 'manager'];

    private const RULES = [
        'shop.updated' => ['owner'],
        'membership.created' => ['owner'],
        'membership.disabled' => ['owner'],
        'membership.enabled' => ['owner'],
        'category.upserted' => self::MANAGERS,
        'product.created' => self::MANAGERS,
        'product.updated' => self::MANAGERS,
        'product.deactivated' => self::MANAGERS,
        'stock.adjusted' => self::MANAGERS,
        'cash_session.opened' => self::ALL,
        'cash_movement.recorded' => self::ALL,
        'cash_session.closed' => self::ALL,
        'sale.validated' => self::ALL,
        // Un caissier peut l'envoyer ; SaleCancelProjector vérifie la personne qui a autorisé.
        'sale.cancelled' => self::ALL,
        'discount.upserted' => self::MANAGERS,
        'customer.upserted' => self::ALL,
        'customer.credit_limit_set' => self::MANAGERS,
        'credit.repaid' => self::ALL,
        'loyalty.redeemed' => self::ALL,
        'loyalty_settings.updated' => self::MANAGERS,
        'settings.updated' => self::MANAGERS,
        'pin.failed' => self::ALL,
        'alert.closed' => self::MANAGERS,
    ];

    public static function allows(string $eventType, ?string $role): bool
    {
        return null !== $role && in_array($role, self::RULES[$eventType] ?? [], true);
    }

    public static function knows(string $eventType): bool
    {
        return isset(self::RULES[$eventType]);
    }
}
