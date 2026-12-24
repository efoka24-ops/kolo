<?php

namespace App\Controller\Admin;

use App\Admin\AdminAudit;
use App\Admin\AdminAuth;
use App\Admin\AdminInvitations;
use App\Admin\AdminMetrics;
use App\Admin\AdminView;
use App\Billing\SubscriptionService;
use App\Db\PlanSeeder;
use App\Support\Clock;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\RedirectResponse;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\HttpFoundation\Response;
use Symfony\Component\HttpKernel\Exception\NotFoundHttpException;
use Symfony\Component\Routing\Attribute\Route;

/**
 * Back-office Super admin TRU GROUP (US22). Aucune page ne montre de PIN, de fiche client
 * d'un commerçant, ni ne permet de modifier une vente, un ticket ou une clôture.
 */
final class AdminPagesController
{
    public function __construct(
        private readonly Connection $db,
        private readonly AdminAuth $auth,
        private readonly AdminView $view,
        private readonly AdminMetrics $metrics,
        private readonly AdminAudit $audit,
        private readonly AdminInvitations $invitations,
        private readonly SubscriptionService $subscriptions,
    ) {
    }

    #[Route('/admin', name: 'admin_overview', methods: ['GET'])]
    public function overview(Request $request): Response
    {
        $admin = $this->auth->require($request);
        $period = (string) $request->query->get('periode', 'mois');
        if (!isset(AdminMetrics::PERIODS[$period])) {
            $period = 'mois';
        }

        return $this->view->render($request, $admin, 'admin/overview.html.twig', 'overview', [
            'm' => $this->metrics->overview($period), 'periods' => AdminMetrics::PERIODS,
        ]);
    }

    #[Route('/admin/commercants', name: 'admin_merchants', methods: ['GET'])]
    public function merchants(Request $request): Response
    {
        $admin = $this->auth->require($request);
        $q = trim((string) $request->query->get('q', ''));
        $filter = (string) $request->query->get('filtre', '');
        $where = ['1 = 1'];
        $params = [];
        if ('' !== $q) {
            $where[] = '(LOWER(s.name) LIKE ? OR LOWER(u.name) LIKE ? OR LOWER(u.email) LIKE ? OR u.msisdn LIKE ?)';
            $like = '%'.mb_strtolower($q).'%';
            array_push($params, $like, $like, $like, '%'.preg_replace('/\D/', '', $q).'%');
        }
        $since = gmdate('Y-m-d\TH:i:s.000\Z', time() - 86400);
        $where[] = match ($filter) {
            'payants' => SubscriptionService::sqlState('paid', SubscriptionService::today()),
            'essai' => SubscriptionService::sqlState('trial', SubscriptionService::today()),
            'retard' => SubscriptionService::sqlState('late', SubscriptionService::today()),
            'impayes' => SubscriptionService::sqlState('unpaid', SubscriptionService::today()),
            'incomplets' => "s.status = 'incomplete'",
            'suspendus' => "s.status = 'suspended'",
            'risque' => "EXISTS (SELECT 1 FROM alerts a WHERE a.shop_id = s.id AND a.status = 'open')",
            default => '1 = 1',
        };
        $rows = $this->db->fetchAllAssociative(
            'SELECT s.id, s.name, s.status, s.plan_code, s.access_until, s.blocked_after, s.created_at, s.address, u.name AS owner_name,
                    (SELECT COUNT(*) FROM subscription_entries e WHERE e.shop_id = s.id AND e.kind = \'payment\' AND e.cancelled_at IS NULL) AS payments,
                    (SELECT COUNT(*) FROM devices d WHERE d.shop_id = s.id) AS devices,
                    (SELECT MAX(d.last_sync_at) FROM devices d WHERE d.shop_id = s.id) AS last_sync_at,
                    (SELECT COUNT(*) FROM alerts a WHERE a.shop_id = s.id AND a.status = \'open\') AS alerts,
                    (SELECT COUNT(*) FROM sales v WHERE v.shop_id = s.id AND v.status = \'validated\' AND v.occurred_at >= ?) AS sales_24h
               FROM shops s JOIN users u ON u.id = s.owner_id
              WHERE '.implode(' AND ', $where).'
              ORDER BY s.created_at DESC LIMIT 200',
            [$since, ...$params]
        );

        $today = SubscriptionService::today();
        foreach ($rows as &$r) {
            $r['sub_state'] = null !== $r['access_until'] && $today > $r['access_until']
                ? ($today > ($r['blocked_after'] ?? $r['access_until']) ? 'unpaid' : 'late')
                : ((int) $r['payments'] > 0 ? 'paid' : 'trial');
        }
        unset($r);

        return $this->view->render($request, $admin, 'admin/merchants.html.twig', 'merchants', ['shops' => $rows, 'q' => $q, 'filter' => $filter]);
    }

    #[Route('/admin/commercants/{id}', name: 'admin_merchant', methods: ['GET'], requirements: ['id' => '[0-9a-f-]{36}'])]
    public function merchant(Request $request, string $id): Response
    {
        $admin = $this->auth->require($request);
        $shop = $this->shop($id);
        $users = $this->db->fetchAllAssociative(
            'SELECT u.id AS user_id, u.name, u.email, u.email_verified_at, u.msisdn, u.msisdn_verified_at, m.role, m.status
               FROM memberships m JOIN users u ON u.id = m.user_id WHERE m.shop_id = ? ORDER BY m.role, u.name',
            [$id]
        );
        $devices = $this->db->fetchAllAssociative(
            'SELECT label, platform, app_version, series_prefix, status, last_sync_at, last_seq_received FROM devices WHERE shop_id = ? ORDER BY series_prefix',
            [$id]
        );
        $activity = $this->db->fetchAssociative(
            "SELECT COUNT(*) AS sales, SUM(total) AS total, MAX(occurred_at) AS last_sale,
                    SUM(CASE WHEN occurred_at >= ? THEN 1 ELSE 0 END) AS sales_30d
               FROM sales WHERE shop_id = ? AND status = 'validated'",
            [gmdate('Y-m-d\TH:i:s.000\Z', time() - 30 * 86400), $id]
        );
        $alerts = $this->db->fetchAllAssociative('SELECT type, message, status, raised_at FROM alerts WHERE shop_id = ? ORDER BY raised_at DESC LIMIT 20', [$id]);
        $journal = $this->db->fetchAllAssociative(
            "SELECT e.action, e.details, e.created_at, a.name AS agent FROM admin_audit_entries e LEFT JOIN admin_users a ON a.id = e.admin_id
              WHERE e.target_type = 'shop' AND e.target_id = ? ORDER BY e.id DESC LIMIT 20",
            [$id]
        );
        $plan = $this->db->fetchAssociative('SELECT * FROM plans WHERE code = ?', [$shop['plan_code']]);
        $subscription = [
            'state' => $this->subscriptions->state($shop),
            'fee' => $this->subscriptions->fee($shop),
            'custom_fee' => null !== $shop['monthly_fee_fcfa'],
            'sizes' => PlanSeeder::activeSizes($this->db),
            'months' => SubscriptionService::MONTHS,
            'methods' => SubscriptionService::METHODS,
            'entries' => $this->db->fetchAllAssociative(
                'SELECT e.*, a.name AS agent, c.name AS canceller FROM subscription_entries e
                   LEFT JOIN admin_users a ON a.id = e.recorded_by LEFT JOIN admin_users c ON c.id = e.cancelled_by
                  WHERE e.shop_id = ? ORDER BY e.created_at DESC',
                [$id]
            ),
            'helpers' => [
                'products' => (int) $this->db->fetchOne('SELECT COUNT(*) FROM products WHERE shop_id = ? AND active = ?', [$id, true], [\PDO::PARAM_STR, \PDO::PARAM_BOOL]),
                'members' => (int) $this->db->fetchOne("SELECT COUNT(*) FROM memberships WHERE shop_id = ? AND status = 'active'", [$id]),
                'revenue_30d' => (int) $this->db->fetchOne(
                    "SELECT SUM(total) FROM sales WHERE shop_id = ? AND status = 'validated' AND occurred_at >= ?",
                    [$id, gmdate('Y-m-d\\TH:i:s.000\\Z', time() - 30 * 86400)]
                ),
            ],
        ];

        return $this->view->render($request, $admin, 'admin/merchant.html.twig', 'merchants', [
            'shop' => $shop, 'users' => $users, 'devices' => $devices, 'activity' => $activity, 'alerts' => $alerts,
            'journal' => $journal, 'plan' => $plan ?: null, 'sub' => $subscription, 'owner' => $this->db->fetchOne('SELECT name FROM users WHERE id = ?', [$shop['owner_id']]),
        ]);
    }

    #[Route('/admin/commercants/{id}/suspendre', name: 'admin_merchant_suspend', methods: ['POST'], requirements: ['id' => '[0-9a-f-]{36}'])]
    public function suspend(Request $request, string $id): Response
    {
        $admin = $this->auth->require($request, ['support']);
        $this->auth->checkCsrf($request);
        $shop = $this->shop($id);
        $reason = trim((string) $request->request->get('reason', ''));
        if ('suspended' !== $shop['status']) {
            if (mb_strlen($reason) < 5) {
                $this->view->flash($request, 'Indiquez le motif de la suspension.');

                return new RedirectResponse("/admin/commercants/$id");
            }
            $this->db->update('shops', ['status' => 'suspended', 'status_before_suspension' => $shop['status'], 'updated_at' => Clock::now()], ['id' => $id]);
            $this->audit->log($admin['id'], 'shop_suspended', 'shop', $id, $reason);
            $this->view->flash($request, 'Commerce suspendu. Ses téléphones ne peuvent plus synchroniser ; rien n’est perdu.');
        }

        return new RedirectResponse("/admin/commercants/$id");
    }

    #[Route('/admin/commercants/{id}/reactiver', name: 'admin_merchant_reactivate', methods: ['POST'], requirements: ['id' => '[0-9a-f-]{36}'])]
    public function reactivate(Request $request, string $id): Response
    {
        $admin = $this->auth->require($request, ['support']);
        $this->auth->checkCsrf($request);
        $shop = $this->shop($id);
        if ('suspended' === $shop['status']) {
            $this->db->update('shops', ['status' => $shop['status_before_suspension'] ?? 'active', 'status_before_suspension' => null, 'updated_at' => Clock::now()], ['id' => $id]);
            $this->audit->log($admin['id'], 'shop_reactivated', 'shop', $id);
            $this->view->flash($request, 'Commerce réactivé. Les téléphones vont envoyer ce qu’ils ont gardé.');
        }

        return new RedirectResponse("/admin/commercants/$id");
    }

    #[Route('/admin/alertes', name: 'admin_alerts', methods: ['GET'])]
    public function alerts(Request $request): Response
    {
        $admin = $this->auth->require($request);
        $alerts = $this->db->fetchAllAssociative(
            "SELECT a.type, a.message, a.raised_at, s.id AS shop_id, s.name AS shop_name FROM alerts a JOIN shops s ON s.id = a.shop_id
              WHERE a.status = 'open' ORDER BY a.raised_at DESC LIMIT 200"
        );
        $journal = $this->db->fetchAllAssociative(
            'SELECT e.action, e.target_type, e.target_id, e.details, e.created_at, a.name AS agent
               FROM admin_audit_entries e LEFT JOIN admin_users a ON a.id = e.admin_id ORDER BY e.id DESC LIMIT 100'
        );

        return $this->view->render($request, $admin, 'admin/alerts.html.twig', 'alerts', ['alerts' => $alerts, 'journal' => $journal]);
    }

    #[Route('/admin/plans', name: 'admin_plans', methods: ['GET', 'POST'])]
    public function plans(Request $request): Response
    {
        $admin = $this->auth->require($request);
        if ($request->isMethod('POST')) {
            $admin = $this->auth->require($request, ['super_admin']);
            $this->auth->checkCsrf($request);
            foreach ($this->db->fetchAllAssociative('SELECT code, name, price_fcfa, (SELECT COUNT(*) FROM shops s WHERE s.plan_code = plans.code) AS shops FROM plans WHERE active = ?', [true], ['boolean']) as $p) {
                $code = $p['code'];
                if ('1' === $request->request->get('hide_'.$code)) {
                    if ((int) $p['shops'] > 0 || PlanSeeder::DEFAULT_SIZE === $code) {
                        $this->view->flash($request, sprintf('« %s » ne peut pas être masquée : des commerces l’utilisent ou c’est la taille par défaut.', $p['name']));
                    } else {
                        $this->db->update('plans', ['active' => false], ['code' => $code], ['active' => 'boolean']);
                        $this->audit->log($admin['id'], 'plan_hidden', 'plan', $code, $p['name']);
                    }
                    continue;
                }
                $name = trim((string) $request->request->get('name_'.$code, $p['name']));
                if ('' !== $name && mb_strlen($name) <= 32 && $name !== $p['name']) {
                    $this->db->update('plans', ['name' => $name], ['code' => $code]);
                    $this->audit->log($admin['id'], 'plan_renamed', 'plan', $code, sprintf('%s → %s', $p['name'], $name));
                }
                $raw = trim((string) $request->request->get('price_'.$code, ''));
                $price = '' === $raw ? null : (int) preg_replace('/\D/', '', $raw);
                if (null !== $price && $price !== (null === $p['price_fcfa'] ? null : (int) $p['price_fcfa'])) {
                    $this->db->update('plans', ['price_fcfa' => $price], ['code' => $code]);
                    $this->audit->log($admin['id'], 'plan_price_changed', 'plan', $code, sprintf('%s → %s F', $p['price_fcfa'] ?? 'à définir', $price));
                }
            }
            $newName = trim((string) $request->request->get('new_name', ''));
            $newPrice = trim((string) $request->request->get('new_price', ''));
            if ('' !== $newName && '' !== $newPrice && mb_strlen($newName) <= 32) {
                $code = 't'.substr(bin2hex(random_bytes(4)), 0, 7);
                $sort = (int) $this->db->fetchOne('SELECT MAX(sort) FROM plans') + 1;
                $this->db->insert('plans', [
                    'code' => $code, 'name' => $newName, 'price_fcfa' => (int) preg_replace('/\D/', '', $newPrice), 'sort' => $sort,
                    'max_shops' => null, 'max_products' => null, 'max_cashiers' => null, 'report_level' => 'full', 'pdf_reports' => true, 'active' => true,
                ], ['pdf_reports' => 'boolean', 'active' => 'boolean']);
                $this->audit->log($admin['id'], 'plan_created', 'plan', $code, $newName);
            }
            $this->view->flash($request, 'Tailles et tarifs enregistrés. Un nouveau tarif s’applique aux commerces qui suivent le tarif de la taille, à leur prochain paiement.');

            return new RedirectResponse('/admin/plans');
        }
        $plans = $this->db->fetchAllAssociative(
            'SELECT p.*, (SELECT COUNT(*) FROM shops s WHERE s.plan_code = p.code) AS shops,
                    (SELECT COUNT(*) FROM shops s WHERE s.plan_code = p.code AND s.monthly_fee_fcfa IS NULL) AS shops_reference
               FROM plans p WHERE p.active = ? ORDER BY p.sort',
            [true],
            ['boolean']
        );

        return $this->view->render($request, $admin, 'admin/plans.html.twig', 'plans', ['plans' => $plans]);
    }

    #[Route('/admin/equipe', name: 'admin_team', methods: ['GET', 'POST'])]
    public function team(Request $request): Response
    {
        $admin = $this->auth->require($request, ['super_admin']);
        $error = null;
        if ($request->isMethod('POST')) {
            $this->auth->checkCsrf($request);
            $action = (string) $request->request->get('action', 'invite');
            $target = (string) $request->request->get('id', '');
            if ('invite' === $action) {
                try {
                    $this->invitations->invite((string) $request->request->get('email'), (string) $request->request->get('name'), (string) $request->request->get('role'), $admin['id']);
                    $this->audit->log($admin['id'], 'agent_invited', 'admin_user', null, (string) $request->request->get('role'));
                    $this->view->flash($request, 'Invitation envoyée par e-mail (valable 48 heures).');

                    return new RedirectResponse('/admin/equipe');
                } catch (\InvalidArgumentException $e) {
                    $error = $e->getMessage();
                }
            } else {
                try {
                    $this->teamAction($admin, $action, $target, (string) $request->request->get('role', ''), $request);

                    return new RedirectResponse('/admin/equipe');
                } catch (\InvalidArgumentException $e) {
                    $error = $e->getMessage();
                }
            }
        }
        $agents = $this->db->fetchAllAssociative('SELECT id, name, email, role, status, last_login_at FROM admin_users ORDER BY status, name');

        return $this->view->render($request, $admin, 'admin/team.html.twig', 'team', [
            'agents' => $agents, 'roles' => AdminAuth::ROLES, 'rights' => AdminAuth::RIGHTS, 'error' => $error,
            'last_super' => 1 >= (int) $this->db->fetchOne("SELECT COUNT(*) FROM admin_users WHERE role = 'super_admin' AND status = 'active'"),
        ]);
    }

    /** Actions sur un agent : jamais sur soi-même, et jamais sans un Super admin actif restant. */
    private function teamAction(array $admin, string $action, string $target, string $role, Request $request): void
    {
        $agent = $this->db->fetchAssociative('SELECT * FROM admin_users WHERE id = ?', [$target]);
        if (false === $agent) {
            throw new \InvalidArgumentException('Agent introuvable.');
        }
        if ($agent['id'] === $admin['id']) {
            throw new \InvalidArgumentException('Vous ne pouvez pas modifier votre propre compte ici.');
        }
        $othersSuper = (int) $this->db->fetchOne("SELECT COUNT(*) FROM admin_users WHERE role = 'super_admin' AND status = 'active' AND id <> ?", [$agent['id']]);
        $removesSuper = 'super_admin' === $agent['role'] && 'active' === $agent['status'] && (\in_array($action, ['disable', 'reset'], true) || ('role' === $action && 'super_admin' !== $role));
        if ($removesSuper && 0 === $othersSuper) {
            throw new \InvalidArgumentException('Il faut toujours au moins un Super admin actif.');
        }
        $now = Clock::now();
        switch ($action) {
            case 'disable':
            case 'enable':
                $from = 'disable' === $action ? 'active' : 'disabled';
                if ($agent['status'] !== $from) {
                    throw new \InvalidArgumentException('Action impossible pour ce statut.');
                }
                $this->db->update('admin_users', ['status' => 'disable' === $action ? 'disabled' : 'active', 'updated_at' => $now], ['id' => $agent['id']]);
                $this->audit->log($admin['id'], 'disable' === $action ? 'agent_disabled' : 'agent_enabled', 'admin_user', $agent['id']);
                $this->view->flash($request, 'disable' === $action ? 'Agent désactivé : il ne peut plus se connecter.' : 'Agent réactivé.');
                break;
            case 'role':
                if (!isset(AdminAuth::ROLES[$role])) {
                    throw new \InvalidArgumentException('Rôle inconnu.');
                }
                if ($role !== $agent['role']) {
                    $this->db->update('admin_users', ['role' => $role, 'updated_at' => $now], ['id' => $agent['id']]);
                    $this->audit->log($admin['id'], 'agent_role_changed', 'admin_user', $agent['id'], $agent['role'].' → '.$role);
                }
                $this->view->flash($request, 'Rôle de '.$agent['name'].' : '.AdminAuth::ROLES[$role].'.');
                break;
            case 'resend':
                if ('invited' !== $agent['status']) {
                    throw new \InvalidArgumentException('Cet agent a déjà activé son compte.');
                }
                $this->invitations->invite($agent['email'], $agent['name'], $agent['role'], $admin['id']);
                $this->audit->log($admin['id'], 'agent_reinvited', 'admin_user', $agent['id']);
                $this->view->flash($request, 'Nouvelle invitation envoyée (valable 48 heures) ; l’ancien lien ne marche plus.');
                break;
            case 'cancel':
                if ('invited' !== $agent['status']) {
                    throw new \InvalidArgumentException('Seule une invitation en attente peut être annulée.');
                }
                $this->db->delete('admin_invitations', ['admin_id' => $agent['id']]);
                $this->db->delete('admin_users', ['id' => $agent['id'], 'status' => 'invited']);
                $this->audit->log($admin['id'], 'agent_invite_cancelled', 'admin_user', $agent['id']);
                $this->view->flash($request, 'Invitation annulée.');
                break;
            case 'reset':
                if ('active' !== $agent['status']) {
                    throw new \InvalidArgumentException('Seul un agent actif peut être réinitialisé.');
                }
                // L'agent est déconnecté tout de suite et reçoit un nouveau lien pour choisir mot de passe et code.
                $this->db->update('admin_users', ['status' => 'invited', 'password_hash' => null, 'totp_secret' => null, 'totp_last_step' => 0, 'failed_logins' => 0, 'locked_until' => null, 'updated_at' => $now], ['id' => $agent['id']]);
                $this->invitations->invite($agent['email'], $agent['name'], $agent['role'], $admin['id']);
                $this->audit->log($admin['id'], 'agent_reset', 'admin_user', $agent['id']);
                $this->view->flash($request, $agent['name'].' est déconnecté et reçoit un lien pour choisir un nouveau mot de passe et un nouveau code.');
                break;
            default:
                throw new \InvalidArgumentException('Action inconnue.');
        }
    }

    #[Route('/admin/support', name: 'admin_support', methods: ['GET', 'POST'])]
    public function support(Request $request): Response
    {
        $admin = $this->auth->require($request, ['support']);
        if ($request->isMethod('POST')) {
            $this->auth->checkCsrf($request);
            $id = (string) $request->request->get('id', '');
            $status = (string) $request->request->get('status', '');
            if (\in_array($status, ['new', 'open', 'closed'], true)) {
                $this->db->update('support_tickets', ['status' => $status, 'assigned_to' => 'new' === $status ? null : $admin['id']], ['id' => $id]);
                $this->audit->log($admin['id'], 'ticket_'.$status, 'support_ticket', $id);
            }

            return new RedirectResponse('/admin/support');
        }
        $tickets = $this->db->fetchAllAssociative(
            "SELECT t.*, s.name AS shop_name, a.name AS agent FROM support_tickets t
               LEFT JOIN shops s ON s.id = t.shop_id LEFT JOIN admin_users a ON a.id = t.assigned_to
              ORDER BY CASE t.status WHEN 'new' THEN 0 WHEN 'open' THEN 1 ELSE 2 END, t.created_at DESC LIMIT 200"
        );

        return $this->view->render($request, $admin, 'admin/support.html.twig', 'support', ['tickets' => $tickets]);
    }

    #[Route('/admin/supervision', name: 'admin_supervision', methods: ['GET'])]
    public function supervision(Request $request): Response
    {
        $admin = $this->auth->require($request, ['super_admin']);
        $since = gmdate('Y-m-d\TH:i:s.000\Z', time() - 86400);

        return $this->view->render($request, $admin, 'admin/supervision.html.twig', 'supervision', [
            'versions' => $this->db->fetchAllAssociative(
                "SELECT COALESCE(app_version, '?') AS version, platform, COUNT(*) AS devices,
                        SUM(CASE WHEN last_sync_at >= ? THEN 1 ELSE 0 END) AS fresh
                   FROM devices WHERE status = 'active' GROUP BY app_version, platform ORDER BY version DESC",
                [$since]
            ),
            'events' => $this->db->fetchAllAssociative('SELECT status, COUNT(*) AS n FROM events WHERE received_at >= ? GROUP BY status', [$since]),
            'rejected' => $this->db->fetchAllAssociative(
                "SELECT e.type, e.reason, e.received_at, s.name AS shop_name FROM events e LEFT JOIN shops s ON s.id = e.shop_id
                  WHERE e.status = 'rejected' ORDER BY e.received_at DESC LIMIT 30"
            ),
            'mails' => $this->db->fetchAllAssociative('SELECT template, status, COUNT(*) AS n FROM outgoing_mails WHERE created_at >= ? GROUP BY template, status', [$since]),
        ]);
    }

    private function shop(string $id): array
    {
        $shop = $this->db->fetchAssociative('SELECT * FROM shops WHERE id = ?', [$id]);
        if (false === $shop) {
            throw new NotFoundHttpException();
        }

        return $shop;
    }
}
