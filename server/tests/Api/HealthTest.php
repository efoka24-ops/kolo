<?php

namespace App\Tests\Api;

use App\Tests\KoloTestCase;

final class HealthTest extends KoloTestCase
{
    public function testHealthReportsDatabase(): void
    {
        $r = $this->json('GET', '/api/v1/health');
        self::assertSame(200, $this->status());
        self::assertSame('ok', $r['status']);
        self::assertSame('ok', $r['db']);
    }

    public function testDeployRouteIsHiddenWithoutToken(): void
    {
        $this->json('POST', '/deploy/migrate');
        self::assertSame(404, $this->status());
        $this->json('POST', '/deploy/migrate', [], null, ['X-Deploy-Token' => 'mauvais']);
        self::assertSame(404, $this->status());
    }

    public function testDeployRouteMigratesWithToken(): void
    {
        $r = $this->json('POST', '/deploy/migrate', [], null, ['X-Deploy-Token' => $_ENV['DEPLOY_TOKEN'] ?? $_SERVER['DEPLOY_TOKEN']]);
        self::assertSame(200, $this->status(), json_encode($r));
        self::assertSame(0, $r['schema_statements']);
    }
}
