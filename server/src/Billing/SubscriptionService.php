<?php

namespace App\Billing;

use App\Db\PlanSeeder;
use App\Notification\NotificationChannel;
use App\Support\Clock;
use App\Support\Ids;
use App\Support\Rules;
use App\Sync\ChangeLog;
use Doctrine\DBAL\Connection;

/**
 * Abonnement d'un commerce (spec 002) : essai gratuit, puis période payée.
 *
 * `shops.access_until` est la dernière date (heure du Cameroun, incluse) où la caisse est ouverte.
 * Après elle, le délai de grâce (règle `grace_days`) laisse vendre jusqu'à `shops.blocked_after` (« En retard ») ;
 * le lendemain, la caisse est bloquée (« Impayé »). Elle se recalcule toujours en rejouant le registre `subscription_entries` à partir de la fin
 * d'essai : un paiement annulé reste dans le registre, il est seulement ignoré.
 */
final class SubscriptionService
{
    public const TZ = 'Africa/Douala';
    public const MONTHS = [1, 3, 6, 12];
    public const METHODS = ['trugroup_money' => 'TRU GROUP Money', 'cash' => 'Espèces', 'transfer' => 'Virement', 'other' => 'Autre'];
    public const STATES = ['trial' => 'En essai', 'paid' => 'En règle', 'late' => 'En retard', 'unpaid' => 'Impayé'];

    public function __construct(
        private readonly Connection $db,
        private readonly ChangeLog $changes,
        private readonly NotificationChannel $notifier,
        private readonly string $supportInbox,
    ) {
    }

    /** Condition SQL (alias `s` pour shops) d'un état d'abonnement à la date donnée (AAAA-MM-JJ, contrôlée). */
    public static function sqlState(string $state, string $today): string
    {
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $today)) {
            throw new \InvalidArgumentException('Date invalide.');
        }
        $paid = "EXISTS (SELECT 1 FROM subscription_entries e WHERE e.shop_id = s.id AND e.kind = 'payment' AND e.cancelled_at IS NULL)";
        $open = "(s.access_until IS NULL OR s.access_until >= '$today')";

        return match ($state) {
            'unpaid' => "COALESCE(s.blocked_after, s.access_until) < '$today'",
            'late' => "s.access_until < '$today' AND COALESCE(s.blocked_after, s.access_until) >= '$today'",
            'paid' => "$open AND $paid",
            'trial' => "$open AND NOT $paid",
            'soon' => "s.access_until >= '$today' AND s.access_until <= '".self::addDays($today, 7)."'",
            default => throw new \InvalidArgumentException('État inconnu.'),
        };
    }

    /** Montant mensuel en SQL (alias `s`) : le montant fixé, sinon le tarif de la taille. */
    public const SQL_FEE = 'COALESCE(s.monthly_fee_fcfa, (SELECT p.price_fcfa FROM plans p WHERE p.code = s.plan_code), 0)';

    public static function today(): string
    {
        return (new \DateTimeImmutable('now', new \DateTimeZone(self::TZ)))->format('Y-m-d');
    }

    public static function addDays(string $date, int $days): string
    {
        return (new \DateTimeImmutable($date))->modify(sprintf('%+d days', $days))->format('Y-m-d');
    }

    /** Date du Cameroun d'un horodatage UTC du serveur. */
    public static function localDate(string $utc): string
    {
        return (new \DateTimeImmutable($utc))->setTimezone(new \DateTimeZone(self::TZ))->format('Y-m-d');
    }

    /** Dernier jour où la caisse vend encore : échéance + délai de grâce. */
    public function blockedAfter(?string $accessUntil): ?string
    {
        return null === $accessUntil ? null : self::addDays($accessUntil, Rules::value($this->db, 'grace_days'));
    }

    /** Essai d'un commerce qui vient d'être créé (dans la transaction de création). */
    public function startTrial(string $shopId): void
    {
        $end = self::addDays(self::today(), Rules::value($this->db, 'trial_days'));
        $this->db->update('shops', ['trial_ends_at' => $end, 'access_until' => $end, 'blocked_after' => $this->blockedAfter($end), 'plan_code' => PlanSeeder::DEFAULT_SIZE], ['id' => $shopId]);
    }

    /** Le délai de grâce a changé : nouvelle date de blocage pour tous les commerces. Renvoie le nombre de commerces touchés. */
    public function refreshGrace(): int
    {
        $n = 0;
        foreach ($this->db->fetchAllAssociative('SELECT id, access_until, blocked_after FROM shops WHERE access_until IS NOT NULL') as $s) {
            $b = $this->blockedAfter($s['access_until']);
            if ($b !== $s['blocked_after']) {
                $this->db->update('shops', ['blocked_after' => $b, 'updated_at' => Clock::now()], ['id' => $s['id']]);
                $this->changes->snapshot($s['id'], 'shop', 'shops', $s['id']);
                ++$n;
            }
        }

        return $n;
    }

    /** Mise en service : les commerces qui n'ont pas encore d'échéance reçoivent un essai à partir d'aujourd'hui. */
    public function backfill(): int
    {
        $ids = $this->db->fetchFirstColumn('SELECT id FROM shops WHERE access_until IS NULL');
        $end = self::addDays(self::today(), Rules::value($this->db, 'trial_days'));
        foreach ($ids as $id) {
            $this->db->update('shops', ['trial_ends_at' => $end, 'access_until' => $end, 'blocked_after' => $this->blockedAfter($end), 'updated_at' => Clock::now()], ['id' => $id]);
            $this->changes->snapshot($id, 'shop', 'shops', $id);
        }

        return count($ids) + $this->refreshGrace();
    }

    /** Rejoue le registre et enregistre la nouvelle échéance ; la ligne redescend aux téléphones. */
    public function recompute(string $shopId): ?string
    {
        $shop = $this->shop($shopId);
        $until = $shop['trial_ends_at'];
        if (null === $until) {
            return $shop['access_until'];
        }
        $entries = $this->db->fetchAllAssociative('SELECT * FROM subscription_entries WHERE shop_id = ? ORDER BY created_at, id', [$shopId]);
        foreach ($entries as $e) {
            if (null !== $e['cancelled_at']) {
                continue;
            }
            $base = max($until, self::addDays(self::localDate($e['created_at']), -1));
            $start = self::addDays($base, 1);
            $until = 'payment' === $e['kind']
                ? (new \DateTimeImmutable($start))->modify(sprintf('+%d months', (int) $e['months']))->modify('-1 day')->format('Y-m-d')
                : self::addDays($base, (int) $e['days']);
            $this->db->update('subscription_entries', ['period_start' => $start, 'period_end' => $until], ['id' => $e['id']]);
        }
        $this->db->update('shops', ['access_until' => $until, 'blocked_after' => $this->blockedAfter($until), 'updated_at' => Clock::now()], ['id' => $shopId]);
        $this->changes->snapshot($shopId, 'shop', 'shops', $shopId);

        return $until;
    }

    public function state(array $shop, ?string $today = null): string
    {
        $today ??= self::today();
        if (null !== $shop['access_until'] && $today > $shop['access_until']) {
            return $today > ($shop['blocked_after'] ?? $shop['access_until']) ? 'unpaid' : 'late';
        }
        $paid = (int) $this->db->fetchOne("SELECT COUNT(*) FROM subscription_entries WHERE shop_id = ? AND kind = 'payment' AND cancelled_at IS NULL", [$shop['id']]);

        return $paid > 0 ? 'paid' : 'trial';
    }

    public function fee(array $shop): int
    {
        if (null !== $shop['monthly_fee_fcfa']) {
            return (int) $shop['monthly_fee_fcfa'];
        }

        return (int) ($this->db->fetchOne('SELECT price_fcfa FROM plans WHERE code = ?', [$shop['plan_code']]) ?: 0);
    }

    /** Ce que voit le téléphone (le propriétaire voit aussi ses paiements). */
    public function describe(string $shopId, bool $owner): array
    {
        $shop = $this->shop($shopId);
        $data = [
            'state' => $this->state($shop),
            'access_until' => $shop['access_until'],
            'blocked_after' => $shop['blocked_after'] ?? $shop['access_until'],
            'grace_days' => Rules::value($this->db, 'grace_days'),
            'trial_ends_at' => $shop['trial_ends_at'],
            'size' => $shop['plan_code'],
            'size_name' => $this->db->fetchOne('SELECT name FROM plans WHERE code = ?', [$shop['plan_code']]) ?: null,
            'monthly_fee_fcfa' => $this->fee($shop),
            'server_date' => self::today(),
            'support_email' => $this->supportInbox,
        ];
        if ($owner) {
            $data['payments'] = array_map(static fn (array $e): array => [
                'date' => self::localDate($e['created_at']), 'months' => (int) $e['months'], 'amount_fcfa' => (int) $e['amount_fcfa'],
                'period_start' => $e['period_start'], 'period_end' => $e['period_end'],
            ], $this->db->fetchAllAssociative(
                "SELECT * FROM subscription_entries WHERE shop_id = ? AND kind = 'payment' AND cancelled_at IS NULL ORDER BY created_at DESC LIMIT 24",
                [$shopId]
            ));
        }

        return $data;
    }

    public function setSize(string $shopId, string $size, ?int $fee): void
    {
        if (false === $this->db->fetchOne('SELECT code FROM plans WHERE code = ? AND active = ?', [$size, true], [\Doctrine\DBAL\ParameterType::STRING, \Doctrine\DBAL\ParameterType::BOOLEAN])) {
            throw new \InvalidArgumentException('Taille inconnue.');
        }
        if (null !== $fee && ($fee < 0 || $fee > 10_000_000)) {
            throw new \InvalidArgumentException('Montant invalide.');
        }
        $this->db->update('shops', ['plan_code' => $size, 'monthly_fee_fcfa' => $fee, 'updated_at' => Clock::now()], ['id' => $shopId]);
        $this->changes->snapshot($shopId, 'shop', 'shops', $shopId);
    }

    /** Enregistre un paiement confirmé ; l'accès est rétabli tout de suite. Renvoie l'entrée. */
    public function recordPayment(string $shopId, int $months, int $amount, string $method, string $reference, string $recordedBy, string $note = ''): array
    {
        if (!in_array($months, self::MONTHS, true)) {
            throw new \InvalidArgumentException('Durée : 1, 3, 6 ou 12 mois.');
        }
        if ($amount < 0 || $amount > 100_000_000) {
            throw new \InvalidArgumentException('Montant invalide.');
        }
        if (!isset(self::METHODS[$method])) {
            throw new \InvalidArgumentException('Moyen de paiement inconnu.');
        }
        $reference = trim($reference);
        if ('trugroup_money' === $method && '' === $reference) {
            throw new \InvalidArgumentException('Indiquez la référence de la transaction.');
        }
        $id = Ids::new();
        $this->db->transactional(function () use ($id, $shopId, $months, $amount, $method, $reference, $note, $recordedBy) {
            $this->db->insert('subscription_entries', [
                'id' => $id, 'shop_id' => $shopId, 'kind' => 'payment', 'months' => $months, 'amount_fcfa' => $amount,
                'method' => $method, 'reference' => mb_substr($reference, 0, 64) ?: null, 'note' => mb_substr(trim($note), 0, 255) ?: null,
                'recorded_by' => $recordedBy, 'created_at' => Clock::now(),
            ]);
            $this->recompute($shopId);
        });
        $entry = $this->db->fetchAssociative('SELECT * FROM subscription_entries WHERE id = ?', [$id]);
        $this->receipt($shopId, $entry);

        return $entry;
    }

    public function extend(string $shopId, int $days, string $note, string $by): array
    {
        if ($days < 1 || $days > 366) {
            throw new \InvalidArgumentException('Durée : de 1 à 366 jours.');
        }
        $id = Ids::new();
        $this->db->transactional(function () use ($id, $shopId, $days, $note, $by) {
            $this->db->insert('subscription_entries', [
                'id' => $id, 'shop_id' => $shopId, 'kind' => 'extension', 'days' => $days, 'amount_fcfa' => 0,
                'note' => mb_substr(trim($note), 0, 255), 'recorded_by' => $by, 'created_at' => Clock::now(),
            ]);
            $this->recompute($shopId);
        });

        return $this->db->fetchAssociative('SELECT * FROM subscription_entries WHERE id = ?', [$id]);
    }

    /** Annule une entrée saisie par erreur : elle reste visible, l'échéance est recalculée. */
    public function cancel(string $shopId, string $entryId, string $reason, string $by): void
    {
        $entry = $this->db->fetchAssociative('SELECT * FROM subscription_entries WHERE id = ? AND shop_id = ?', [$entryId, $shopId]);
        if (false === $entry || null !== $entry['cancelled_at']) {
            throw new \InvalidArgumentException('Entrée introuvable ou déjà annulée.');
        }
        $this->db->transactional(function () use ($entryId, $shopId, $reason, $by) {
            $this->db->update('subscription_entries', ['cancelled_at' => Clock::now(), 'cancelled_by' => $by, 'cancel_reason' => mb_substr(trim($reason), 0, 255)], ['id' => $entryId]);
            $this->recompute($shopId);
        });
    }

    public function shop(string $shopId): array
    {
        $shop = $this->db->fetchAssociative('SELECT * FROM shops WHERE id = ?', [$shopId]);

        return false === $shop ? throw new \InvalidArgumentException('Commerce introuvable.') : $shop;
    }

    /** E-mail au propriétaire ; un échec d'envoi n'empêche rien (il reste visible en supervision). */
    public function mailOwner(string $shopId, string $template, array $context): bool
    {
        $owner = $this->db->fetchAssociative(
            "SELECT u.email, u.name, u.locale, s.name AS shop_name FROM shops s JOIN users u ON u.id = s.owner_id WHERE s.id = ? AND u.email IS NOT NULL AND u.email <> ''",
            [$shopId]
        );
        if (false === $owner) {
            return false;
        }

        return $this->notifier->send($owner['email'], $template, $context + ['name' => $owner['name'], 'shop_name' => $owner['shop_name'], 'support_email' => $this->supportInbox], $owner['locale'] ?: 'fr', $shopId);
    }

    private function receipt(string $shopId, array $entry): void
    {
        $this->mailOwner($shopId, 'subscription_receipt', [
            'amount' => (int) $entry['amount_fcfa'], 'months' => (int) $entry['months'], 'method' => self::METHODS[$entry['method']] ?? $entry['method'],
            'reference' => $entry['reference'], 'period_start' => $entry['period_start'], 'period_end' => $entry['period_end'],
        ]);
    }
}
