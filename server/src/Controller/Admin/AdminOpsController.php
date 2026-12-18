<?php

namespace App\Controller\Admin;

use App\Admin\AdminAudit;
use App\Admin\AdminAuth;
use App\Admin\AdminView;
use App\Notification\NotificationChannel;
use App\Support\Clock;
use App\Support\Ids;
use App\Support\Rules;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\RedirectResponse;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\HttpFoundation\Response;
use Symfony\Component\HttpFoundation\StreamedResponse;
use Symfony\Component\HttpKernel\Exception\NotFoundHttpException;
use Symfony\Component\Routing\Attribute\Route;

/** Back-office (suite) : règles, abonnements, paiements, communication, actions sur un commerce. */
final class AdminOpsController
{
    public const SEGMENTS = [
        'all' => 'Tous les propriétaires',
        'paying' => 'Abonnés payants (Standard, Premium)',
        'basique' => 'Plan Basique',
        'incomplete' => 'Configuration incomplète',
        'inactive' => 'Sans vente depuis 14 jours',
    ];

    public function __construct(
        private readonly Connection $db,
        private readonly AdminAuth $auth,
        private readonly AdminView $view,
        private readonly AdminAudit $audit,
        private readonly NotificationChannel $notifier,
    ) {
    }

    #[Route('/admin/regles', name: 'admin_rules', methods: ['GET', 'POST'])]
    public function rules(Request $request): Response
    {
        $admin = $this->auth->require($request);
        if ($request->isMethod('POST')) {
            $admin = $this->auth->require($request, ['super_admin']);
            $this->auth->checkCsrf($request);
            foreach (Rules::ALL as $name => [$default, $min, $max]) {
                $raw = trim((string) $request->request->get($name, ''));
                if ('' === $raw || !preg_match('/^\d+$/', $raw)) {
                    continue;
                }
                $value = max($min, min($max, (int) $raw));
                $old = Rules::value($this->db, $name);
                if ($value !== $old) {
                    $this->db->executeStatement('DELETE FROM settings WHERE name = ?', [$name]);
                    $this->db->insert('settings', ['name' => $name, 'value' => (string) $value, 'updated_at' => Clock::now(), 'updated_by' => $admin['id']]);
                    $this->audit->log($admin['id'], 'rule_changed', 'setting', $name, "$old → $value");
                }
            }
            $this->view->flash($request, 'Règles enregistrées. Elles s’appliquent aux prochaines synchros.');

            return new RedirectResponse('/admin/regles');
        }
        $rules = [];
        foreach (Rules::ALL as $name => [$default, $min, $max, $label, $help]) {
            $rules[] = compact('name', 'default', 'min', 'max', 'label', 'help') + ['value' => Rules::value($this->db, $name)];
        }

        return $this->view->render($request, $admin, 'admin/rules.html.twig', 'rules', ['rules' => $rules]);
    }

    #[Route('/admin/abonnements', name: 'admin_subscriptions', methods: ['GET'])]
    public function subscriptions(Request $request): Response
    {
        $admin = $this->auth->require($request, ['finance']);
        $now = Clock::now();
        $soon = Clock::inSeconds(7 * 86400);

        return $this->view->render($request, $admin, 'admin/subscriptions.html.twig', 'subscriptions', [
            'plans' => $this->db->fetchAllAssociative(
                "SELECT p.code, p.name, p.price_fcfa,
                        (SELECT COUNT(*) FROM shops s WHERE s.plan_code = p.code AND s.status <> 'suspended') AS shops
                   FROM plans p ORDER BY p.sort"
            ),
            'expiring' => $this->db->fetchAllAssociative(
                "SELECT s.id, s.name, s.plan_code, s.plan_expires_at, u.name AS owner FROM shops s JOIN users u ON u.id = s.owner_id
                  WHERE s.plan_code <> 'basique' AND s.plan_expires_at IS NOT NULL AND s.plan_expires_at <= ? ORDER BY s.plan_expires_at",
                [$soon]
            ),
            'now' => $now,
        ]);
    }

    #[Route('/admin/paiements', name: 'admin_payments', methods: ['GET'])]
    public function payments(Request $request): Response
    {
        $admin = $this->auth->require($request, ['finance']);
        $from = gmdate('Y-m-d\TH:i:s.000\Z', time() - 30 * 86400);
        $mm = "p.method = 'mobile_money' AND s.occurred_at >= ?";
        $kpi = $this->db->fetchAssociative(
            "SELECT SUM(CASE WHEN p.status = 'confirmed' AND p.amount > 0 THEN p.amount ELSE 0 END) AS volume,
                    SUM(CASE WHEN p.amount > 0 THEN 1 ELSE 0 END) AS tx,
                    SUM(CASE WHEN p.status = 'failed' THEN 1 ELSE 0 END) AS failed,
                    SUM(CASE WHEN p.amount < 0 THEN 1 ELSE 0 END) AS refunds,
                    SUM(CASE WHEN p.amount < 0 THEN -p.amount ELSE 0 END) AS refunded
               FROM payments p JOIN sales s ON s.id = p.sale_id WHERE $mm",
            [$from]
        );
        $rows = $this->db->fetchAllAssociative(
            "SELECT s.occurred_at, s.ticket_no, sh.id AS shop_id, sh.name AS shop_name, p.amount, p.status, p.operator_ref
               FROM payments p JOIN sales s ON s.id = p.sale_id JOIN shops sh ON sh.id = s.shop_id
              WHERE $mm ORDER BY s.occurred_at DESC LIMIT 200",
            [$from]
        );

        return $this->view->render($request, $admin, 'admin/payments.html.twig', 'payments', ['kpi' => $kpi, 'rows' => $rows]);
    }

    #[Route('/admin/communication', name: 'admin_communication', methods: ['GET', 'POST'])]
    public function communication(Request $request): Response
    {
        $admin = $this->auth->require($request, ['support']);
        $error = null;
        if ($request->isMethod('POST')) {
            $this->auth->checkCsrf($request);
            $segment = (string) $request->request->get('segment', '');
            $subject = trim((string) $request->request->get('subject', ''));
            $body = trim((string) $request->request->get('body', ''));
            if (!isset(self::SEGMENTS[$segment])) {
                $error = 'Choisissez à qui écrire.';
            } elseif (mb_strlen($subject) < 3 || mb_strlen($subject) > 150 || mb_strlen($body) < 10) {
                $error = 'Écrivez un objet (3 à 150 caractères) et un message.';
            } elseif ('envoyer' !== $request->request->get('confirm')) {
                $error = 'Cochez la case de confirmation avant d’envoyer.';
            } else {
                $sent = 0;
                foreach ($this->recipients($segment) as $r) {
                    if ($this->notifier->send($r['email'], 'campaign', ['subject' => $subject, 'body' => $body, 'name' => $r['name'], 'shop_name' => $r['shop_name']], $r['locale'] ?: 'fr', $r['shop_id'])) {
                        ++$sent;
                    }
                }
                $id = Ids::new();
                $this->db->insert('campaigns', ['id' => $id, 'segment' => $segment, 'subject' => $subject, 'body' => $body, 'recipients' => $sent, 'sent_by' => $admin['id'], 'created_at' => Clock::now()]);
                $this->audit->log($admin['id'], 'campaign_sent', 'campaign', $id, sprintf('%s · %d destinataire(s)', self::SEGMENTS[$segment], $sent));
                $this->view->flash($request, sprintf('Message envoyé à %d propriétaire%s.', $sent, $sent > 1 ? 's' : ''));

                return new RedirectResponse('/admin/communication');
            }
        }
        $counts = [];
        foreach (array_keys(self::SEGMENTS) as $s) {
            $counts[$s] = \count($this->recipients($s));
        }

        return $this->view->render($request, $admin, 'admin/communication.html.twig', 'communication', [
            'segments' => self::SEGMENTS, 'segment_counts' => $counts, 'error' => $error, 'form' => $request->request->all(),
            'history' => $this->db->fetchAllAssociative('SELECT c.*, a.name AS agent FROM campaigns c LEFT JOIN admin_users a ON a.id = c.sent_by ORDER BY c.created_at DESC LIMIT 30'),
        ]);
    }

    /** Propriétaires d'un segment ayant une adresse e-mail (un e-mail par propriétaire et par commerce). */
    private function recipients(string $segment): array
    {
        $since = gmdate('Y-m-d\TH:i:s.000\Z', time() - 14 * 86400);
        $cond = match ($segment) {
            'paying' => "s.plan_code <> 'basique'",
            'basique' => "s.plan_code = 'basique'",
            'incomplete' => "s.status = 'incomplete'",
            'inactive' => "NOT EXISTS (SELECT 1 FROM sales v WHERE v.shop_id = s.id AND v.occurred_at >= '$since')",
            default => '1 = 1',
        };

        return $this->db->fetchAllAssociative(
            "SELECT u.email, u.name, u.locale, s.id AS shop_id, s.name AS shop_name FROM shops s JOIN users u ON u.id = s.owner_id
              WHERE s.status <> 'suspended' AND u.status = 'active' AND u.email IS NOT NULL AND u.email <> '' AND $cond"
        );
    }

    #[Route('/admin/commercants/{id}/prolonger', name: 'admin_merchant_extend', methods: ['POST'], requirements: ['id' => '[0-9a-f-]{36}'])]
    public function extend(Request $request, string $id): Response
    {
        $admin = $this->auth->require($request, ['finance']);
        $this->auth->checkCsrf($request);
        $shop = $this->shop($id);
        $plan = (string) $request->request->get('plan', $shop['plan_code']);
        $days = (int) $request->request->get('days', 0);
        $reason = trim((string) $request->request->get('reason', ''));
        if (false === $this->db->fetchOne('SELECT code FROM plans WHERE code = ?', [$plan]) || $days < 1 || $days > 366 || mb_strlen($reason) < 5) {
            $this->view->flash($request, 'Choisissez un plan, une durée de 1 à 366 jours et un motif.');

            return new RedirectResponse("/admin/commercants/$id");
        }
        $base = null !== $shop['plan_expires_at'] && $shop['plan_expires_at'] > Clock::now() && $plan === $shop['plan_code']
            ? new \DateTimeImmutable($shop['plan_expires_at']) : new \DateTimeImmutable('now', new \DateTimeZone('UTC'));
        $until = $base->modify("+$days days")->setTimezone(new \DateTimeZone('UTC'))->format('Y-m-d\TH:i:s.v\Z');
        $this->db->update('shops', ['plan_code' => $plan, 'plan_expires_at' => 'basique' === $plan ? null : $until, 'updated_at' => Clock::now()], ['id' => $id]);
        $this->audit->log($admin['id'], 'plan_extended', 'shop', $id, sprintf('%s, %d jour(s) — %s', $plan, $days, $reason));
        $this->view->flash($request, 'Abonnement mis à jour.');

        return new RedirectResponse("/admin/commercants/$id");
    }

    #[Route('/admin/commercants/{id}/transferer', name: 'admin_merchant_transfer', methods: ['POST'], requirements: ['id' => '[0-9a-f-]{36}'])]
    public function transfer(Request $request, string $id): Response
    {
        $admin = $this->auth->require($request, ['support']);
        $this->auth->checkCsrf($request);
        $shop = $this->shop($id);
        $to = (string) $request->request->get('user_id', '');
        $reason = trim((string) $request->request->get('reason', ''));
        $member = $this->db->fetchAssociative("SELECT user_id FROM memberships WHERE shop_id = ? AND user_id = ? AND status = 'active' AND role <> 'owner'", [$id, $to]);
        if (false === $member || mb_strlen($reason) < 5) {
            $this->view->flash($request, 'Choisissez un membre actif du commerce et indiquez le motif (litige sur une adresse ou un numéro, par exemple).');

            return new RedirectResponse("/admin/commercants/$id");
        }
        $this->db->transactional(function () use ($id, $shop, $to) {
            $now = Clock::now();
            $this->db->update('memberships', ['role' => 'manager', 'updated_at' => $now], ['shop_id' => $id, 'user_id' => $shop['owner_id']]);
            $this->db->update('memberships', ['role' => 'owner', 'updated_at' => $now], ['shop_id' => $id, 'user_id' => $to]);
            $this->db->update('shops', ['owner_id' => $to, 'updated_at' => $now], ['id' => $id]);
        });
        $this->audit->log($admin['id'], 'ownership_transferred', 'shop', $id, $reason);
        $this->view->flash($request, 'Propriété transférée. L’ancien propriétaire devient gérant ; les deux personnes doivent se reconnecter sur leur téléphone.');

        return new RedirectResponse("/admin/commercants/$id");
    }

    /** Export pour litige fiscal : les ventes du commerce, sans aucune donnée client. */
    #[Route('/admin/commercants/{id}/export', name: 'admin_merchant_export', methods: ['POST'], requirements: ['id' => '[0-9a-f-]{36}'])]
    public function export(Request $request, string $id): Response
    {
        $admin = $this->auth->require($request, ['support', 'finance']);
        $this->auth->checkCsrf($request);
        $shop = $this->shop($id);
        $this->audit->log($admin['id'], 'tax_export', 'shop', $id);
        $rows = $this->db->fetchAllAssociative(
            'SELECT s.id, s.occurred_at, s.ticket_no, s.status, s.subtotal, s.discount_total, s.total, u.name AS cashier, d.series_prefix
               FROM sales s LEFT JOIN users u ON u.id = s.user_id LEFT JOIN devices d ON d.id = s.device_id
              WHERE s.shop_id = ? ORDER BY s.occurred_at',
            [$id]
        );
        $name = preg_replace('/[^a-z0-9]+/', '-', mb_strtolower(iconv('UTF-8', 'ASCII//TRANSLIT', $shop['name']) ?: 'commerce'));
        $db = $this->db;
        $response = new StreamedResponse(function () use ($rows, $shop, $db) {
            $out = fopen('php://output', 'w');
            fwrite($out, "\xEF\xBB\xBF");
            fputcsv($out, ['Commerce', $shop['name'], 'RCCM', $shop['rccm'] ?? '', 'NIU', $shop['niu'] ?? ''], ';');
            fputcsv($out, ['Date (UTC)', 'Ticket', 'Statut', 'Sous-total', 'Remise', 'Total', 'Paiements', 'Caissier', 'Série'], ';');
            foreach ($rows as $r) {
                $pays = array_map(fn ($p) => $p['method'].':'.$p['amount'], $db->fetchAllAssociative('SELECT method, amount FROM payments WHERE sale_id = ?', [$r['id']]));
                fputcsv($out, [$r['occurred_at'], $r['ticket_no'], $r['status'], $r['subtotal'], $r['discount_total'], $r['total'], implode(' + ', $pays), $r['cashier'], $r['series_prefix']], ';');
            }
            fclose($out);
        });
        $response->headers->set('Content-Type', 'text/csv; charset=UTF-8');
        $response->headers->set('Content-Disposition', sprintf('attachment; filename="kolo-ventes-%s-%s.csv"', trim($name, '-'), gmdate('Ymd')));
        $response->headers->set('Cache-Control', 'no-store');

        return $response;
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
