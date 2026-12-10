<?php

namespace App\Tests\Unit;

use App\Support\Qty;
use App\Sync\CanonicalJson;
use App\Sync\HashChain;
use PHPUnit\Framework\TestCase;

final class CanonicalJsonTest extends TestCase
{
    public function testKeysSortedAtEveryLevelWithoutSpaces(): void
    {
        self::assertSame('{"a":1,"b":{"x":"é/ü","y":[3,1]}}', CanonicalJson::encode(['b' => ['y' => [3, 1], 'x' => 'é/ü'], 'a' => 1]));
    }

    public function testEmptyObjectAndEmptyListStayDistinct(): void
    {
        self::assertSame('{"l":[],"o":{}}', CanonicalJson::encode(CanonicalJson::decode('{"o":{},"l":[]}')));
    }

    public function testFloatsAreForbidden(): void
    {
        $this->expectException(\InvalidArgumentException::class);
        CanonicalJson::encode(['qty' => 1.5]);
    }

    /** Vecteur partagé avec l'application mobile (mobile/test/core/hash_chain_test.dart). */
    public function testHashChainReferenceVector(): void
    {
        $h = HashChain::compute(HashChain::GENESIS, '11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222', 1, 'category.upserted', ['name' => 'Boissons', 'category_id' => '33333333-3333-4333-8333-333333333333', 'color' => '#3FAE7A', 'is_food' => true]);
        $expected = hash('sha256', HashChain::GENESIS.'|11111111-1111-4111-8111-111111111111|22222222-2222-4222-8222-222222222222|1|category.upserted|{"category_id":"33333333-3333-4333-8333-333333333333","color":"#3FAE7A","is_food":true,"name":"Boissons"}');
        self::assertSame($expected, $h);
    }

    public function testQuantitiesInThousandths(): void
    {
        self::assertSame(1500, Qty::toMilli('1.5'));
        self::assertSame(-2000, Qty::toMilli('-2.000'));
        self::assertSame('0.250', Qty::fromMilli(250));
        self::assertSame('-1.000', Qty::fromMilli(-1000));
    }
}
