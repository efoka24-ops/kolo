<?php

namespace App\Controller\Ops;

use App\Admin\AdminAudit;
use App\Admin\AdminInvitations;
use App\Billing\SubscriptionService;
use App\Db\PlanSeeder;
use App\Db\SchemaUpdater;
use App\Ops\Scheduler;
use Symfony\Component\HttpFoundation\JsonResponse;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\HttpKernel\Exception\NotFoundHttpException;
use Symfony\Component\HttpKernel\KernelInterface;
use Symfony\Component\Routing\Attribute\Route;

/**
 * Mise à jour de la base après un déploiement FTP (pas de ligne de commande sur l'hébergement).
 * Protégée par DEPLOY_TOKEN ; sans jeton valide, la route n'existe pas (404).
 */
final class DeployController
{
    public function __construct(
        private readonly SchemaUpdater $schema,
        private readonly PlanSeeder $plans,
        private readonly KernelInterface $kernel,
        private readonly AdminInvitations $invitations,
        private readonly AdminAudit $audit,
        private readonly SubscriptionService $subscriptions,
        private readonly Scheduler $scheduler,
        private readonly string $deployToken,
    ) {
    }

    #[Route('/deploy/migrate')]
    public function migrate(Request $request): JsonResponse
    {
        $this->guard($request);
        $statements = $this->schema->update();
        $seeded = $this->plans->seed();

        return new JsonResponse([
            'status' => 'ok',
            'schema_statements' => count($statements),
            'plans_added' => $seeded,
            'trials_started' => $this->subscriptions->backfill(),
            'old_caches_removed' => $this->removeOldCaches(),
        ]);
    }

    /** Tâche cron Camoo par HTTP (T026) : `curl -s -X POST -H "X-Deploy-Token: …" https://kolo.trugroup.cm/deploy/cron`. */
    #[Route('/deploy/cron')]
    public function cron(Request $request): JsonResponse
    {
        $this->guard($request);
        $report = $this->scheduler->tick('1' === $request->query->get('force'));

        return new JsonResponse(null === $report ? ['status' => 'skipped'] : ['status' => 'ok'] + $report);
    }

    /**
     * Invite un Super admin du back-office (le premier, ou en secours si plus personne ne peut se
     * connecter). Le lien d'activation part uniquement par e-mail : il n'apparaît pas dans la réponse.
     */
    #[Route('/deploy/admin-invite')]
    public function adminInvite(Request $request): JsonResponse
    {
        $this->guard($request);
        $body = json_decode((string) $request->getContent(), true) ?: [];
        try {
            $this->invitations->invite((string) ($body['email'] ?? ''), (string) ($body['name'] ?? ''), 'super_admin', null);
        } catch (\InvalidArgumentException $e) {
            return new JsonResponse(['status' => 'refused', 'message' => $e->getMessage()], 422);
        }
        $this->audit->log(null, 'bootstrap_invite', 'admin_user');

        return new JsonResponse(['status' => 'sent']);
    }

    private function guard(Request $request): void
    {
        if (!$request->isMethod('POST')) {
            throw new NotFoundHttpException();
        }
        $given = (string) $request->headers->get('X-Deploy-Token', '');
        if (strlen($this->deployToken) < 32 || !hash_equals($this->deployToken, $given)) {
            throw new NotFoundHttpException();
        }
    }

    private function removeOldCaches(): int
    {
        $current = realpath($this->kernel->getCacheDir());
        $removed = 0;
        foreach (glob($this->kernel->getProjectDir().'/var/cache/prod*', GLOB_ONLYDIR) ?: [] as $dir) {
            if (realpath($dir) !== $current) {
                self::rmrf($dir);
                ++$removed;
            }
        }

        return $removed;
    }

    private static function rmrf(string $dir): void
    {
        $it = new \RecursiveIteratorIterator(new \RecursiveDirectoryIterator($dir, \FilesystemIterator::SKIP_DOTS), \RecursiveIteratorIterator::CHILD_FIRST);
        foreach ($it as $f) {
            $f->isDir() && !$f->isLink() ? @rmdir($f->getPathname()) : @unlink($f->getPathname());
        }
        @rmdir($dir);
    }
}
