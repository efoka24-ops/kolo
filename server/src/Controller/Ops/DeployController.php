<?php

namespace App\Controller\Ops;

use App\Db\PlanSeeder;
use App\Db\SchemaUpdater;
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
        private readonly string $deployToken,
    ) {
    }

    #[Route('/deploy/migrate')]
    public function migrate(Request $request): JsonResponse
    {
        if (!$request->isMethod('POST')) {
            throw new NotFoundHttpException();
        }
        $given = (string) $request->headers->get('X-Deploy-Token', '');
        if (strlen($this->deployToken) < 32 || !hash_equals($this->deployToken, $given)) {
            throw new NotFoundHttpException();
        }
        $statements = $this->schema->update();
        $seeded = $this->plans->seed();

        return new JsonResponse([
            'status' => 'ok',
            'schema_statements' => count($statements),
            'plans_added' => $seeded,
            'old_caches_removed' => $this->removeOldCaches(),
        ]);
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
