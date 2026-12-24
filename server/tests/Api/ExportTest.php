<?php

namespace App\Tests\Api;

use App\Support\Ids;
use App\Tests\KoloTestCase;

/** Export complet des données (FR-051) : propriétaire seul, lien par e-mail, ZIP de CSV et journal. */
final class ExportTest extends KoloTestCase
{
    public function testOwnerGetsALinkToAZipOfCsvAndTheJournal(): void
    {
        [$token, $owner, $device, $shop] = $this->owner();
        $product = Ids::new();
        $this->push($token, $device, [$this->event($device, $shop, $owner, 'product.created', ['product_id' => $product, 'name' => 'Riz parfumé', 'sale_price' => 2000, 'unit' => 'piece', 'initial_stock' => '5.000', 'alert_threshold' => '1.000'])]);

        $r = $this->json('POST', '/api/v1/exports', [], $token);
        self::assertSame(202, $this->status(), json_encode($r));
        self::assertSame(1, (int) $this->db->fetchOne("SELECT COUNT(*) FROM outgoing_mails WHERE template = 'data_export' AND status = 'sent'"));
        $mail = self::getMailerMessages();
        $body = end($mail)->getTextBody();
        self::assertMatchesRegularExpression('#/exports/([0-9a-f]{64})#', $body);
        preg_match('#/exports/([0-9a-f]{64})#', $body, $m);

        $this->client->request('GET', '/exports/'.$m[1]);
        $response = $this->client->getResponse();
        self::assertSame(200, $response->getStatusCode());
        $tmp = tempnam(sys_get_temp_dir(), 'kolo');
        copy($response->getFile()->getPathname(), $tmp);
        $zip = new \ZipArchive();
        self::assertTrue($zip->open($tmp));
        self::assertStringContainsString('Riz parfumé', (string) $zip->getFromName('products.csv'));
        $journal = json_decode((string) $zip->getFromName('journal.json'), true);
        self::assertSame('product.created', $journal[0]['type']);
        self::assertSame('Riz parfumé', $journal[0]['payload']['name']);
        $zip->close();
        unlink($tmp);

        $this->client->request('GET', '/exports/'.str_repeat('0', 64));
        self::assertSame(404, $this->client->getResponse()->getStatusCode());
        self::assertSame(1, (int) $this->db->fetchOne('SELECT COUNT(*) FROM data_exports WHERE downloaded_at IS NOT NULL'));
        self::assertStringNotContainsString($m[1], (string) $this->db->fetchOne('SELECT token_hash FROM data_exports'), 'seule l’empreinte du jeton est gardée');
    }

    public function testOnlyTheOwnerAndAtMostThreePerDay(): void
    {
        [$token, $owner, $device, $shop] = $this->owner();
        for ($i = 0; $i < 3; ++$i) {
            $this->json('POST', '/api/v1/exports', [], $token);
            self::assertSame(202, $this->status());
        }
        $r = $this->json('POST', '/api/v1/exports', [], $token);
        self::assertSame([429, 'too_many_exports'], [$this->status(), $r['error']['code'] ?? $r['code'] ?? null]);
    }
}
