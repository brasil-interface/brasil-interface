<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\NfseDps;
use BrasilInterface\NfseDpsIdInput;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

final class NfseDpsTest extends TestCase
{
    private const CNPJ_ID = 'DPS355030824730000500010100001000000000000001';
    private const ALNUM_ID = 'DPS3550308212ABC34501DE3500001000000000000001';
    private const CPF_ID = 'DPS355030810001234567890900001000000000000001';

    public function testIsValidIdChecksPatternAndNormalises(): void
    {
        self::assertTrue(NfseDps::isValidId(self::CNPJ_ID));
        self::assertTrue(NfseDps::isValidId(self::ALNUM_ID));
        self::assertTrue(NfseDps::isValidId(self::CPF_ID));
        self::assertTrue(NfseDps::isValidId(' ' . strtolower(self::ALNUM_ID) . ' '));
        self::assertTrue(NfseDps::isValidId('DPS 3550308 247300005000101 00001 000000000000001'));

        self::assertFalse(NfseDps::isValidId(''));
        self::assertFalse(NfseDps::isValidId('DPS355030811111234567890900001000000000000001'));
        self::assertFalse(NfseDps::isValidId('NFS355030824730000500010100001000000000000001'));
        self::assertFalse(NfseDps::isValidId('DPS355030834730000500010100001000000000000001'));
        self::assertFalse(NfseDps::isValidId(substr(self::CNPJ_ID, 0, 44)));
        self::assertFalse(NfseDps::isValidId(self::CNPJ_ID . '0'));
        self::assertFalse(NfseDps::isValidId("\xFF"));
        self::assertFalse(NfseDps::isValidId(self::CNPJ_ID . str_repeat(' ', 212)));
    }

    public function testParseIdReturnsFieldsAndStripsCpfPrefix(): void
    {
        self::assertSame(
            [
                'municipalityCode' => '3550308',
                'inscType' => '2',
                'insc' => '47300005000101',
                'series' => '00001',
                'number' => '000000000000001',
            ],
            get_object_vars(NfseDps::parseId(self::CNPJ_ID)),
        );

        self::assertSame(
            [
                'municipalityCode' => '3550308',
                'inscType' => '2',
                'insc' => '12ABC34501DE35',
                'series' => '00001',
                'number' => '000000000000001',
            ],
            get_object_vars(NfseDps::parseId(strtolower(self::ALNUM_ID))),
        );

        self::assertSame(
            [
                'municipalityCode' => '3550308',
                'inscType' => '1',
                'insc' => '12345678909',
                'series' => '00001',
                'number' => '000000000000001',
            ],
            get_object_vars(NfseDps::parseId(self::CPF_ID)),
        );
    }

    public function testParseIdRaisesInvalidInputWithRuleR1(): void
    {
        foreach (['', 'bad', 'NFS' . substr(self::CNPJ_ID, 3), "\xFF"] as $value) {
            $this->expectInvalidInput('nfseDps.parseId', 'nfseDps.R1', fn() => NfseDps::parseId($value));
        }
    }

    public function testBuildIdBuildsAndPadsFields(): void
    {
        self::assertSame(
            self::CNPJ_ID,
            NfseDps::buildId(new NfseDpsIdInput('3550308', '2', '47300005000101', '1', '1')),
        );
        self::assertSame(
            self::ALNUM_ID,
            NfseDps::buildId(new NfseDpsIdInput("\u{00A0}3550308 ", ' 2 ', ' 12abc34501de35 ', ' 1 ', ' 1 ')),
        );
        self::assertSame(
            self::CPF_ID,
            NfseDps::buildId(new NfseDpsIdInput('3550308', '1', '12345678909', '1', '1')),
        );
    }

    /** @return iterable<string, array{string, string, string, string, string}> */
    public static function badBuildInputs(): iterable
    {
        yield 'short municipality' => ['355030', '2', '47300005000101', '1', '1'];
        yield 'invalid utf-8 municipality' => ["\xFF", '2', '47300005000101', '1', '1'];
        yield 'bad inscType' => ['3550308', '3', '47300005000101', '1', '1'];
        yield 'cpf wrong length' => ['3550308', '1', '1234567890', '1', '1'];
        yield 'cpf with letter' => ['3550308', '1', '1234567890A', '1', '1'];
        yield 'cnpj wrong length' => ['3550308', '2', '4730000500010', '1', '1'];
        yield 'cnpj with symbol' => ['3550308', '2', '47.300.005/0001', '1', '1'];
        yield 'empty series' => ['3550308', '2', '47300005000101', '', '1'];
        yield 'long series' => ['3550308', '2', '47300005000101', '123456', '1'];
        yield 'empty number' => ['3550308', '2', '47300005000101', '1', ''];
        yield 'long number' => ['3550308', '2', '47300005000101', '1', '1234567890123456'];
    }

    #[DataProvider('badBuildInputs')]
    public function testBuildIdRaisesInvalidInputWithRuleR3(
        string $municipalityCode,
        string $inscType,
        string $insc,
        string $series,
        string $number,
    ): void {
        $this->expectInvalidInput(
            'nfseDps.buildId',
            'nfseDps.R3',
            fn() => NfseDps::buildId(new NfseDpsIdInput($municipalityCode, $inscType, $insc, $series, $number)),
        );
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
            self::assertNull($e->field);
        }
    }

    public function testRegistryRejectsBadInput(): void
    {
        $call = \BrasilInterface\Generated\NfseDpsRegistry::calls()['nfseDps.buildId'];
        foreach (['bad', (object) ['extra' => '1']] as $arg) {
            try {
                $call([$arg], []);
                self::fail('expected BrasilInterfaceException');
            } catch (BrasilInterfaceException $e) {
                self::assertSame(ErrorKind::InvalidArgument, $e->kind);
            }
        }
    }
}
