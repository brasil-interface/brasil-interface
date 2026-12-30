<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\MdfeKey;
use BrasilInterface\MdfeKeyInput;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

final class MdfeKeyTest extends TestCase
{
    private const VALID = '35260747300005000101580010000000011000000014';
    private const ALNUM = '35260712ABC34501DE35580010000000011100000009';
    private const NFE = '35260747300005000101550010000000011000000013';
    private const CTE = '35260747300005000101570010000000011000000010';
    private const FIELDS = [
        'uf' => '35',
        'yearMonth' => '2026-07',
        'issuer' => '47300005000101',
        'series' => '1',
        'number' => '1',
        'emissionType' => '1',
        'numericCode' => '00000001',
    ];

    public function testIsValidChecksTheLayoutTheModelAndTheCheckDigit(): void
    {
        self::assertTrue(MdfeKey::isValid(self::VALID));
        self::assertTrue(MdfeKey::isValid('3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014'));
        self::assertTrue(MdfeKey::isValid(self::ALNUM), 'letters in the CNPJ root of positions 7 to 18');
        self::assertFalse(MdfeKey::isValid(substr(self::VALID, 0, 43) . '5'), 'check digit 5, not 4');
        self::assertFalse(MdfeKey::isValid(self::CTE), 'a CT-e key is not an MDF-e key');
        self::assertFalse(MdfeKey::isValid(self::NFE), 'an NF-e key is not an MDF-e key');
    }

    /** @return iterable<string, array{string, string}> */
    public static function badValues(): iterable
    {
        yield 'empty' => ['', 'mdfeKey.R1'];
        yield 'forty-three characters' => [substr(self::VALID, 1), 'mdfeKey.R1'];
        yield 'forty-five characters' => [self::VALID . '0', 'mdfeKey.R1'];
        yield 'too long' => [str_repeat('1', 257), 'mdfeKey.R1'];
        yield 'a hyphen' => [str_replace('3526', '35-26', self::VALID), 'mdfeKey.R2'];
        yield 'a fullwidth digit' => ['３' . substr(self::VALID, 1), 'mdfeKey.R2'];
        yield 'a letter at digit position 1' => ['A' . substr(self::VALID, 1), 'mdfeKey.R4'];
        yield 'an NF-e key' => [self::NFE, 'mdfeKey.R5'];
    }

    #[DataProvider('badValues')]
    public function testEveryFunctionRaisesInvalidInputWithTheRuleOfTheFailedCheck(string $value, string $rule): void
    {
        $this->expectInvalidInput('mdfeKey.format', $rule, fn() => MdfeKey::format($value));
        $this->expectInvalidInput('mdfeKey.parse', $rule, fn() => MdfeKey::parse($value));
        $this->expectInvalidInput('mdfeKey.getInfo', $rule, fn() => MdfeKey::getInfo($value));
        self::assertFalse(MdfeKey::isValid($value));
    }

    /** @param \Closure(): mixed $call */
    private function expectInvalidInput(string $fn, string $rule, \Closure $call): void
    {
        try {
            $call();
            self::fail("{$fn} must raise");
        } catch (BrasilInterfaceException $e) {
            self::assertSame(ErrorKind::InvalidInput, $e->kind);
            self::assertSame($fn, $e->function);
            self::assertSame($rule, $e->rule);
        }
    }

    public function testFormatAndParseDoNotCheckTheDigit(): void
    {
        $wrong = substr(self::VALID, 0, 43) . '5';
        self::assertSame('3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0015', MdfeKey::format($wrong));
        self::assertSame($wrong, MdfeKey::parse(' ' . MdfeKey::format($wrong) . ' '));
        self::assertSame('12ABC34501DE35', MdfeKey::getInfo(self::ALNUM)->issuer);
    }

    public function testGetInfoReturnsTheFieldsOfAValidKey(): void
    {
        self::assertSame(
            [
                'uf' => '35',
                'yearMonth' => '2026-07',
                'issuer' => '47300005000101',
                'model' => '58',
                'series' => '001',
                'number' => '000000001',
                'emissionType' => '1',
                'numericCode' => '00000001',
                'checkDigit' => '4',
            ],
            get_object_vars(MdfeKey::getInfo(self::VALID)),
        );
    }

    public function testGetInfoRaisesInvalidCheckDigitWithTheRule(): void
    {
        try {
            MdfeKey::getInfo(substr(self::VALID, 0, 43) . '5');
            self::fail('getInfo must raise');
        } catch (BrasilInterfaceException $e) {
            self::assertSame(ErrorKind::InvalidCheckDigit, $e->kind);
            self::assertSame('mdfeKey.getInfo', $e->function);
            self::assertSame('mdfeKey.R6', $e->rule);
        }
    }

    public function testBuildPadsTheFieldsAndComputesTheCheckDigit(): void
    {
        self::assertSame(self::VALID, MdfeKey::build(new MdfeKeyInput(...self::FIELDS)));
        self::assertSame(self::VALID, MdfeKey::build(new MdfeKeyInput(...array_merge(self::FIELDS, ['series' => '001', 'number' => '000000001']))));
    }

    public function testBuildTakesACpfInTheSeriesOfAPerson(): void
    {
        self::assertSame('35260700017286809725589200000000011000000019', MdfeKey::build(new MdfeKeyInput(...array_merge(self::FIELDS, ['issuer' => '17286809725', 'series' => '920']))));
    }

    /** @return iterable<string, array{string, string}> */
    public static function issuers(): iterable
    {
        yield 'a masked CNPJ' => ['47.300.005/0001-01', '47300005000101'];
        yield 'a CNPJ with letters' => ['12.abc.345/01de-35', '12ABC34501DE35'];
        yield 'a CPF' => ['172.868.097-25', '00017286809725'];
        yield 'a CPF already with three zeros' => ['00017286809725', '00017286809725'];
    }

    #[DataProvider('issuers')]
    public function testBuildTakesACnpjOrACpfAsTheIssuer(string $issuer, string $expected): void
    {
        self::assertSame($expected, MdfeKey::getInfo(MdfeKey::build(new MdfeKeyInput(...array_merge(self::FIELDS, ['issuer' => $issuer, 'emissionType' => '3']))))->issuer);
    }

    /** @return iterable<string, array{0: string, 1: string, 2: string, 3?: string}> */
    public static function badFields(): iterable
    {
        yield 'uf' => ['uf', '20', 'mdfeKey.R12'];
        yield 'year before 2012' => ['yearMonth', '2011-12', 'mdfeKey.R13'];
        yield 'month 13' => ['yearMonth', '2026-13', 'mdfeKey.R13'];
        yield 'issuer of zeros' => ['issuer', '00000000000000', 'mdfeKey.R14'];
        yield 'a CPF that is not valid' => ['issuer', '00117286809725', 'mdfeKey.R14'];
        yield 'series of four digits' => ['series', '1000', 'mdfeKey.R15'];
        yield 'number zero' => ['number', '000', 'mdfeKey.R15'];
        yield 'emission type 4' => ['emissionType', '4', 'mdfeKey.R16'];
        yield 'emission type empty' => ['emissionType', '', 'mdfeKey.R16'];
        yield 'a CPF with the series of a company' => ['issuer', '17286809725', 'mdfeKey.R18', 'series'];
        yield 'a CNPJ with the series of a person' => ['series', '969', 'mdfeKey.R18'];
        yield 'numeric code of one digit' => ['numericCode', '1', 'mdfeKey.R17'];
    }

    #[DataProvider('badFields')]
    public function testBuildRaisesInvalidArgumentWithTheFirstWrongField(string $field, string $value, string $rule, ?string $named = null): void
    {
        try {
            MdfeKey::build(new MdfeKeyInput(...array_merge(self::FIELDS, [$field => $value])));
            self::fail('build must raise');
        } catch (BrasilInterfaceException $e) {
            self::assertSame(ErrorKind::InvalidArgument, $e->kind);
            self::assertSame('mdfeKey.build', $e->function);
            self::assertSame($rule, $e->rule);
            self::assertSame($named ?? $field, $e->field);
        }
    }
}
