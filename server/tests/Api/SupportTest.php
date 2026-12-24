<?php

namespace App\Tests\Api;

use App\Tests\KoloTestCase;

/** « Aide et support » depuis l'application (US22, T152). */
final class SupportTest extends KoloTestCase
{
    public function testTicketFromTheAppWithCopyToSupport(): void
    {
        [$token, , , $shop] = $this->owner();
        $r = $this->json('POST', '/api/v1/support', ['message' => 'Court'], $token);
        self::assertSame(422, $this->status(), json_encode($r));

        $r = $this->json('POST', '/api/v1/support', ['message' => 'Le ticket ne s’imprime plus depuis ce matin.'], $token);
        self::assertSame(201, $this->status(), json_encode($r));
        $t = $this->db->fetchAssociative('SELECT * FROM support_tickets WHERE id = ?', [$r['ticket_id']]);
        self::assertSame(['app', $shop, 'awa@example.cm', 'new'], [$t['source'], $t['shop_id'], $t['email'], $t['status']]);
        $mails = self::getMailerMessages();
        $copy = end($mails);
        self::assertSame('tru.partners@trugroup.cm', $copy->getTo()[0]->getAddress());
        self::assertStringContainsString('Nouveau message de l’application Kolo', $copy->getTextBody());
        self::assertStringContainsString('Boutique Awa', $copy->getTextBody());

        for ($i = 0; $i < 4; ++$i) {
            $this->json('POST', '/api/v1/support', ['message' => 'Encore une question numéro '.$i], $token);
        }
        $this->json('POST', '/api/v1/support', ['message' => 'Une question de trop ici.'], $token);
        self::assertSame(429, $this->status());
    }
}
