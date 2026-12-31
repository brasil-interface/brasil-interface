<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\Court;
use BrasilInterface\CourtInfo;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

final class CourtTest extends TestCase
{
    public function testGetFindsACodeWithSeparatorsAtAnyPlace(): void
    {
        $tjsp = new CourtInfo('826', '8', '26', 'TJSP', 'Tribunal de Justiça de São Paulo');
        foreach (['8.26', '826', '8-26', ' 8 26 ', '8..26', '826' . str_repeat(' ', 253)] as $value) {
            self::assertTrue(Court::isValid($value));
            self::assertEquals($tjsp, Court::get($value));
        }
    }

    public function testGetFollowsTheAnnexOrderOfTheStates(): void
    {
        self::assertSame('TRE-SE', Court::get('6.25')?->acronym);
        self::assertSame('TRE-SP', Court::get('6.26')?->acronym);
    }

    /** @return iterable<string, array{string}> */
    public static function otherValues(): iterable
    {
        yield 'a federal region that does not exist' => ['4.07'];
        yield 'a council that does not exist' => ['6.90'];
        yield 'a state that does not exist' => ['8.28'];
        yield 'a military court that does not exist' => ['9.14'];
        yield 'a slash' => ['8/26'];
        yield 'two digits' => ['82'];
        yield 'four digits' => ['8260'];
        yield 'fullwidth digits' => ["\u{FF18}\u{FF12}\u{FF16}"];
        yield 'an empty value' => [''];
        yield 'over the cap' => ['826' . str_repeat(' ', 254)];
    }

    #[DataProvider('otherValues')]
    public function testGetIsNullForAnythingElse(string $value): void
    {
        self::assertFalse(Court::isValid($value));
        self::assertNull(Court::get($value));
    }

    public function testListGivesThe107CodesInOrder(): void
    {
        $codes = array_map(static fn(CourtInfo $row): string => $row->code, Court::list());
        self::assertCount(107, $codes);
        $sorted = $codes;
        sort($sorted, SORT_STRING);
        self::assertSame($sorted, $codes);
    }
}
