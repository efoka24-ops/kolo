<?php

namespace App\Admin;

use App\Support\Clock;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\Request;

/**
 * Connexion des agents TRU GROUP au back-office : mot de passe puis code à 6 chiffres (TOTP),
 * session de 30 minutes d'inactivité, 5 erreurs → compte bloqué 15 minutes, jeton anti-CSRF
 * sur tout envoi de formulaire. Aucun lien avec les comptes des commerçants.
 */
final class AdminAuth
{
    public const ROLES = [
        'super_admin' => 'Super admin',
        'support' => 'Support',
        'finance' => 'Finance',
        'commercial' => 'Commercial',
        'read_only' => 'Lecture seule',
    ];

    /** Ce que permet chaque rôle (rôles fixes, affichés sur la page « Équipe et droits »). */
    public const RIGHTS = [
        'super_admin' => 'Tout, dont l’équipe, les règles, les tailles et tarifs, l’annulation d’une ligne d’abonnement et la supervision technique.',
        'support' => 'Commerçants : suspendre, réactiver, transférer la propriété, exporter les ventes ; messages du support et communication.',
        'finance' => 'Abonnements : fixer la taille et le montant, enregistrer un paiement, prolonger un accès ; paiements TRU GROUP Money.',
        'commercial' => 'Voit les commerçants et les abonnements, fixe la taille et le montant. N’encaisse pas, ne prolonge pas, ne suspend pas.',
        'read_only' => 'Consulte le tableau de bord, les commerçants, les alertes et les tarifs, sans aucune action.',
    ];
    public const IDLE_SECONDS = 1800;
    public const MAX_FAILURES = 5;
    public const LOCK_SECONDS = 900;

    public function __construct(private readonly Connection $db)
    {
    }

    /** L'agent connecté, ou null. Rafraîchit le délai d'inactivité. */
    public function current(Request $request): ?array
    {
        if (!$request->hasSession()) {
            return null;
        }
        $s = $request->getSession();
        $id = $s->get('admin_id');
        if (null === $id) {
            return null;
        }
        if (time() - (int) $s->get('admin_seen', 0) > self::IDLE_SECONDS) {
            $s->invalidate();

            return null;
        }
        $admin = $this->db->fetchAssociative('SELECT * FROM admin_users WHERE id = ?', [$id]);
        if (false === $admin || 'active' !== $admin['status']) {
            $s->invalidate();

            return null;
        }
        $s->set('admin_seen', time());

        return $admin;
    }

    /** @param list<string> $roles rôles admis en plus du Super admin ; vide = tous les rôles */
    public function require(Request $request, array $roles = []): array
    {
        $admin = $this->current($request);
        if (null === $admin) {
            throw new AdminLoginRequired();
        }
        if ([] !== $roles && 'super_admin' !== $admin['role'] && !\in_array($admin['role'], $roles, true)) {
            throw new AdminForbidden();
        }

        return $admin;
    }

    public static function can(array $admin, string ...$roles): bool
    {
        return 'super_admin' === $admin['role'] || \in_array($admin['role'], $roles, true);
    }

    /**
     * Première étape : e-mail et mot de passe. Renvoie l'agent, ou un message d'erreur qui ne dit
     * pas si l'adresse existe.
     */
    public function checkPassword(string $email, string $password): array|string
    {
        $wrong = 'Adresse ou mot de passe incorrect.';
        $admin = $this->db->fetchAssociative('SELECT * FROM admin_users WHERE email = ?', [mb_strtolower(trim($email))]);
        if (false === $admin || 'active' !== $admin['status'] || null === $admin['password_hash']) {
            password_hash($password, PASSWORD_DEFAULT); // même durée qu'une vraie vérification

            return $wrong;
        }
        if (null !== $admin['locked_until'] && $admin['locked_until'] > Clock::now()) {
            return 'Trop d’essais. Réessayez dans 15 minutes.';
        }
        if (!password_verify($password, $admin['password_hash'])) {
            $this->fail($admin);

            return $wrong;
        }

        return $admin;
    }

    /** Seconde étape : le code à 6 chiffres. Un code déjà utilisé est refusé. */
    public function checkCode(array $admin, string $code): bool
    {
        if (null !== $admin['locked_until'] && $admin['locked_until'] > Clock::now()) {
            return false;
        }
        $step = Totp::verify((string) $admin['totp_secret'], $code, time(), (int) $admin['totp_last_step']);
        if (null === $step) {
            $this->fail($admin);

            return false;
        }
        $this->db->update('admin_users', [
            'totp_last_step' => $step, 'failed_logins' => 0, 'locked_until' => null, 'last_login_at' => Clock::now(), 'updated_at' => Clock::now(),
        ], ['id' => $admin['id']]);

        return true;
    }

    public function login(Request $request, string $adminId): void
    {
        $s = $request->getSession();
        $s->migrate(true);
        $s->remove('admin_pending');
        $s->set('admin_id', $adminId);
        $s->set('admin_seen', time());
    }

    public function logout(Request $request): void
    {
        $request->getSession()->invalidate();
    }

    public function csrf(Request $request): string
    {
        $s = $request->getSession();
        if (!$s->has('admin_csrf')) {
            $s->set('admin_csrf', bin2hex(random_bytes(16)));
        }

        return $s->get('admin_csrf');
    }

    public function checkCsrf(Request $request): void
    {
        $given = (string) $request->request->get('_csrf', '');
        if ('' === $given || !hash_equals($this->csrf($request), $given)) {
            throw new AdminForbidden('Formulaire expiré. Rechargez la page.');
        }
    }

    private function fail(array $admin): void
    {
        $n = (int) $admin['failed_logins'] + 1;
        $this->db->update('admin_users', [
            'failed_logins' => $n >= self::MAX_FAILURES ? 0 : $n,
            'locked_until' => $n >= self::MAX_FAILURES ? Clock::inSeconds(self::LOCK_SECONDS) : $admin['locked_until'],
            'updated_at' => Clock::now(),
        ], ['id' => $admin['id']]);
    }
}
