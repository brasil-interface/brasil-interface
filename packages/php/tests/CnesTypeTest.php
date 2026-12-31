<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\CnesType;
use BrasilInterface\CnesTypeInfo;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

final class CnesTypeTest extends TestCase
{
    /** @return iterable<string, array{string}> */
    public static function validInputs(): iterable
    {
        yield 'first code' => ['01'];
        yield 'two digits 02' => ['02'];
        yield 'two digits 22' => ['22'];
        yield 'two digits 73' => ['73'];
        yield 'last code' => ['85'];
        yield 'one digit 1' => ['1'];
        yield 'one digit 2' => ['2'];
        yield 'one digit 4' => ['4'];
        yield 'one digit 5' => ['5'];
        yield 'one digit 7' => ['7'];
        yield 'trimmed spaces' => [' 01 '];
        yield 'trimmed newlines' => ["\n73\n"];
        yield 'trimmed one digit' => [' 1 '];
        yield 'exactly 256 code points with 01' => ['01' . \str_repeat(' ', 254)];
        yield 'exactly 256 code points with 1' => ['1' . \str_repeat(' ', 255)];
    }

    #[DataProvider('validInputs')]
    public function testIsValidAcceptsKnownOneAndTwoDigitCodes(string $input): void
    {
        self::assertTrue(CnesType::isValid($input));
    }

    /** @return iterable<string, array{string}> */
    public static function invalidInputs(): iterable
    {
        yield 'unknown 00' => ['00'];
        yield 'unknown 03' => ['03'];
        yield 'unknown 06' => ['06'];
        yield 'unknown 99' => ['99'];
        yield 'unknown single 0' => ['0'];
        yield 'unknown single 3' => ['3'];
        yield 'unknown single 6' => ['6'];
        yield 'unknown single 9' => ['9'];
        yield 'empty' => [''];
        yield 'only whitespace' => ['   '];
        yield 'three digits' => ['001'];
        yield 'internal space' => ['0 1'];
        yield 'trailing letter' => ['1a'];
        yield 'leading letter' => ['A1'];
        yield 'trailing dot' => ['01.'];
        yield 'fullwidth two digits' => ['０１'];
        yield 'arabic-indic digits' => ['٠١'];
        yield 'fullwidth one digit' => ['１'];
        yield '257 code points ascii' => ['01' . \str_repeat(' ', 255)];
        yield '257 code points with emoji' => ['01' . \str_repeat(' ', 254) . '😀'];
        yield 'invalid utf8' => ["\xff"];
    }

    #[DataProvider('invalidInputs')]
    public function testIsValidRejectsUnknownAndMalformedInputs(string $input): void
    {
        self::assertFalse(CnesType::isValid($input));
    }

    public function testGetReturnsRecordForValidInputsAndNullOtherwise(): void
    {
        self::assertEquals(new CnesTypeInfo('01', 'POSTO DE SAUDE'), CnesType::get('01'));
        self::assertEquals(new CnesTypeInfo('01', 'POSTO DE SAUDE'), CnesType::get('1'));
        self::assertEquals(new CnesTypeInfo('01', 'POSTO DE SAUDE'), CnesType::get(' 01 '));
        self::assertEquals(new CnesTypeInfo('05', 'HOSPITAL GERAL'), CnesType::get(' 5 '));
        self::assertEquals(new CnesTypeInfo('07', 'HOSPITAL ESPECIALIZADO'), CnesType::get('7'));
        self::assertEquals(new CnesTypeInfo('22', 'CONSULTORIO ISOLADO'), CnesType::get('22'));
        self::assertEquals(new CnesTypeInfo('73', 'PRONTO ATENDIMENTO'), CnesType::get('73'));
        self::assertEquals(new CnesTypeInfo('85', 'CENTRO DE IMUNIZACAO'), CnesType::get('85'));

        self::assertNull(CnesType::get('00'));
        self::assertNull(CnesType::get('03'));
        self::assertNull(CnesType::get('99'));
        self::assertNull(CnesType::get('3'));
        self::assertNull(CnesType::get('001'));
        self::assertNull(CnesType::get('0 1'));
        self::assertNull(CnesType::get(''));
        self::assertNull(CnesType::get('   '));
        self::assertNull(CnesType::get('０１'));
        self::assertNull(CnesType::get('01' . \str_repeat(' ', 255)));
        self::assertNull(CnesType::get("\xff"));
    }

    public function testListReturnsAllThirtyNineRecordsInAscendingCodeOrder(): void
    {
        $items = CnesType::list();
        self::assertCount(39, $items);
        self::assertEquals(new CnesTypeInfo('01', 'POSTO DE SAUDE'), $items[0]);
        self::assertEquals(new CnesTypeInfo('85', 'CENTRO DE IMUNIZACAO'), $items[38]);

        $codes = \array_map(static fn(CnesTypeInfo $item): string => $item->code, $items);
        $sorted = $codes;
        \sort($sorted, \SORT_STRING);
        self::assertSame($sorted, $codes);
        self::assertSame($codes, \array_values(\array_unique($codes)));
    }
}
