<?php

namespace App\Tests\Api;

use App\Logging\PersonalDataMasker;
use Monolog\Level;
use Monolog\LogRecord;
use PHPUnit\Framework\TestCase;

/** T157 : les journaux techniques ne gardent ni e-mail, ni téléphone, ni jeton. */
final class PersonalDataMaskerTest extends TestCase
{
    public function testEmailsPhonesAndTokensAreMasked(): void
    {
        $token = str_repeat('ab12', 16);
        $r = (new PersonalDataMasker())(new LogRecord(new \DateTimeImmutable(), 'app', Level::Error,
            'Échec pour awa@example.cm (+237 690 00 00 01)', ['path' => '/exports/'.$token, 'n' => ['msisdn' => '690000001', 'id' => 'b0000000-0000-4000-8000-000000000117'], 'amount' => 3000]));
        self::assertSame('Échec pour [e-mail] ([téléphone])', $r->message);
        self::assertSame('/exports/[jeton]', $r->context['path']);
        self::assertSame('[téléphone]', $r->context['n']['msisdn']);
        self::assertSame('b0000000-0000-4000-8000-000000000117', $r->context['n']['id'], 'les identifiants techniques restent');
        self::assertSame(3000, $r->context['amount']);
        self::assertSame('C01-000123 · 12 500 F', PersonalDataMasker::mask('C01-000123 · 12 500 F'));
    }
}
