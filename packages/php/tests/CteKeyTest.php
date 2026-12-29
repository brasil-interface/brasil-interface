<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\CteKey;
use BrasilInterface\CteKeyInput;
use BrasilInterface\ErrorKind;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

final class CteKeyTest extends TestCase
{
    private const VALID = '35260747300005000101570010000000011000000010';
    private const ALNUM = '35260712ABC34501DE35570010000000011100000005';
    private const NFE = '35260747300005000101550010000000011000000013';
    private const MDFE = '35260747300005000101580010000000011000000014';
    private const FIELDS = [
        'uf' => '35',
        'yearMonth' => '2026-07',
        'issuer' => '47300005000101',
        'model' => '57',
        'series' => '1',
        'number' => '1',
        'emissionType' => '1',
        'numericCode' => '00000001',
    ];

    public function testIsValidChecksTheLayoutTheModelAndTheCheckDigit(): void
    {
        self::assertTrue(CteKey::isValid(self::VALID));
        self::assertTrue(CteKey::isValid('3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010'));
        self::assertTrue(CteKey::isValid(self::ALNUM), 'letters in the CNPJ root of positions 7 to 18');
        self::assertFalse(CteKey::isValid(substr(self::VALID, 0, 43) . '9'), 'check digit 9, not 0');
        self::assertFalse(CteKey::isValid(self::MDFE), 'an MDF-e key is not a CT-e key');
        self::assertFalse(CteKey::isValid(self::NFE), 'an NF-e key is not a CT-e key');
    }

    /** @return iterable<string, array{string, string}> */
    public static function badValues(): iterable
    {
        yield 'empty' => ['', 'cteKey.R1'];
        yield 'forty-three characters' => [substr(self::VALID, 1), 'cteKey.R1'];
        yield 'forty-five characters' => [self::VALID . '0', 'cteKey.R1'];
        yield 'too long' => [str_repeat('1', 257), 'cteKey.R1'];
        yield 'a hyphen' => [str_replace('3526', '35-26', self::VALID), 'cteKey.R2'];
        yield 'a fullwidth digit' => ['３' . substr(self::VALID, 1), 'cteKey.R2'];
        yield 'a letter at digit position 1' => ['A' . substr(self::VALID, 1), 'cteKey.R4'];
        yield 'an NF-e key' => [self::NFE, 'cteKey.R5'];
    }

    #[DataProvider('badValues')]
    public function testEveryFunctionRaisesInvalidInputWithTheRuleOfTheFailedCheck(string $value, string $rule): void
    {
        $this->expectInvalidInput('cteKey.format', $rule, fn() => CteKey::format($value));
        $this->expectInvalidInput('cteKey.parse', $rule, fn() => CteKey::parse($value));
        $this->expectInvalidInput('cteKey.getInfo', $rule, fn() => CteKey::getInfo($value));
        self::assertFalse(CteKey::isValid($value));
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
        $wrong = substr(self::VALID, 0, 43) . '9';
        self::assertSame('3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0019', CteKey::format($wrong));
        self::assertSame($wrong, CteKey::parse(' ' . CteKey::format($wrong) . ' '));
        self::assertSame('3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010', CteKey::format(self::VALID));
        self::assertSame('12ABC34501DE35', CteKey::getInfo(self::ALNUM)->issuer);
    }

    public function testGetInfoReturnsTheFieldsOfAValidKey(): void
    {
        self::assertSame(
            [
                'uf' => '35',
                'yearMonth' => '2026-07',
                'issuer' => '47300005000101',
                'model' => '57',
                'series' => '001',
                'number' => '000000001',
                'emissionType' => '1',
                'numericCode' => '00000001',
                'checkDigit' => '0',
            ],
            get_object_vars(CteKey::getInfo(self::VALID)),
        );
    }

    public function testGetInfoRaisesInvalidCheckDigitWithTheRule(): void
    {
        try {
            CteKey::getInfo(substr(self::VALID, 0, 43) . '9');
            self::fail('getInfo must raise');
        } catch (BrasilInterfaceException $e) {
            self::assertSame(ErrorKind::InvalidCheckDigit, $e->kind);
            self::assertSame('cteKey.getInfo', $e->function);
            self::assertSame('cteKey.R6', $e->rule);
        }
    }

    public function testBuildPadsTheFieldsAndComputesTheCheckDigit(): void
    {
        self::assertSame(self::VALID, CteKey::build(new CteKeyInput(...self::FIELDS)));
        self::assertSame(self::VALID, CteKey::build(new CteKeyInput(...array_merge(self::FIELDS, ['series' => '001', 'number' => '000000001']))));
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
        self::assertSame($expected, CteKey::getInfo(CteKey::build(new CteKeyInput(...array_merge(self::FIELDS, ['issuer' => $issuer]))))->issuer);
    }

    /** @return iterable<string, array{string, string, string}> */
    public static function badFields(): iterable
    {
        yield 'uf' => ['uf', '20', 'cteKey.R12'];
        yield 'year before 2009' => ['yearMonth', '2008-12', 'cteKey.R13'];
        yield 'month 13' => ['yearMonth', '2026-13', 'cteKey.R13'];
        yield 'issuer of zeros' => ['issuer', '00000000000000', 'cteKey.R14'];
        yield 'a CPF that is not valid' => ['issuer', '00117286809725', 'cteKey.R14'];
        yield 'model 55' => ['model', '55', 'cteKey.R5'];
        yield 'a model that is a method name' => ['model', 'toString', 'cteKey.R5'];
        yield 'series of four digits' => ['series', '1000', 'cteKey.R15'];
        yield 'number zero' => ['number', '000', 'cteKey.R15'];
        yield 'emission type 2' => ['emissionType', '2', 'cteKey.R16'];
        yield 'emission type empty' => ['emissionType', '', 'cteKey.R16'];
        yield 'emission type of two digits' => ['emissionType', '13', 'cteKey.R16'];
        yield 'numeric code of one digit' => ['numericCode', '1', 'cteKey.R17'];
    }

    #[DataProvider('badFields')]
    public function testBuildRaisesInvalidArgumentWithTheFirstWrongField(string $field, string $value, string $rule): void
    {
        try {
            CteKey::build(new CteKeyInput(...array_merge(self::FIELDS, [$field => $value])));
            self::fail('build must raise');
        } catch (BrasilInterfaceException $e) {
            self::assertSame(ErrorKind::InvalidArgument, $e->kind);
            self::assertSame('cteKey.build', $e->function);
            self::assertSame($rule, $e->rule);
            self::assertSame($field, $e->field);
        }
    }
}
