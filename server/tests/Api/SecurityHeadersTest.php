<?php

namespace App\Tests\Api;

use App\Tests\KoloTestCase;

/** T157 : en-têtes de sécurité posés par l'application. */
final class SecurityHeadersTest extends KoloTestCase
{
    public function testApiAdminAndSiteCarrySecurityHeaders(): void
    {
        $this->client->request('GET', '/api/v1/health', [], [], ['HTTPS' => 'on']);
        $h = $this->client->getResponse()->headers;
        self::assertSame('nosniff', $h->get('X-Content-Type-Options'));
        self::assertSame("default-src 'none'; frame-ancestors 'none'", $h->get('Content-Security-Policy'));
        self::assertSame('max-age=31536000', $h->get('Strict-Transport-Security'));
        self::assertStringContainsString('camera=()', (string) $h->get('Permissions-Policy'));

        $this->client->request('GET', '/admin/connexion');
        $h = $this->client->getResponse()->headers;
        self::assertSame('DENY', $h->get('X-Frame-Options'));
        self::assertStringContainsString("frame-ancestors 'none'", (string) $h->get('Content-Security-Policy'));
        self::assertStringContainsString('no-store', (string) $h->get('Cache-Control'));

        $this->client->request('GET', '/');
        $h = $this->client->getResponse()->headers;
        self::assertSame('DENY', $h->get('X-Frame-Options'));
    }
}
