<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\Generated\PhoneData;
use BrasilInterface\Internal\Random;
use BrasilInterface\Phone;
use PHPUnit\Framework\TestCase;

final class PhoneTest extends TestCase
{
    protected function tearDown(): void
    {
        RandomScript::reset();
    }

    /** The rule of the error a call raises, after its kind and spec id are checked. */
    private function raised(callable $call, string $fn): string
    {
        try {
            $call();
        } catch (BrasilInterfaceException $e) {
            self::assertSame(ErrorKind::InvalidInput, $e->kind);
            self::assertSame($fn, $e->function);
            self::assertStringStartsWith($fn . ':', $e->getMessage());

            return (string) $e->rule;
        }
        self::fail("{$fn} did not raise");
    }

    public function testFormatNamesEachFailingRule(): void
    {
        self::assertSame('phone.R2', $this->raised(fn() => Phone::format('+55 11 99999-9999'), 'phone.format'));
        self::assertSame('phone.R1', $this->raised(fn() => Phone::format('1133333'), 'phone.format'));
        self::assertSame('phone.R1', $this->raised(fn() => Phone::format("\xff1133333333"), 'phone.format'));
        self::assertSame('phone.R4', $this->raised(fn() => Phone::format('11 55555-5555'), 'phone.format'));
        self::assertSame('phone.R5', $this->raised(fn() => Phone::format('1199999999'), 'phone.format'));
    }

    public function testFormatMasksFixedAndMobile(): void
    {
        self::assertSame('11 3333-3333', Phone::format('1133333333'));
        self::assertSame('11 99999-9999', Phone::format('(11) 99999-9999'));
    }

    public function testRemoveInternationalDialingCodeRaisesForAnInvalidUtf8OrAnEmptyRest(): void
    {
        $fn = 'phone.removeInternationalDialingCode';
        self::assertSame('phone.R9', $this->raised(fn() => Phone::removeInternationalDialingCode("\xff"), $fn));
        self::assertSame('phone.R9', $this->raised(fn() => Phone::removeInternationalDialingCode(''), $fn));
        self::assertSame('phone.R9', $this->raised(fn() => Phone::removeInternationalDialingCode(" \u{a0} "), $fn));
        self::assertSame('phone.R9', $this->raised(fn() => Phone::removeInternationalDialingCode('+55'), $fn));
        self::assertSame('phone.R9', $this->raised(fn() => Phone::removeInternationalDialingCode('+55   '), $fn));
    }

    public function testRemoveInternationalDialingCodeOnlyTakesALeadingPlus55(): void
    {
        self::assertSame('11 99999-9999', Phone::removeInternationalDialingCode('  +55 11 99999-9999 '));
        self::assertSame('55 3333-3333', Phone::removeInternationalDialingCode('55 3333-3333'));
        self::assertSame('+1 (2)99999-9999', Phone::removeInternationalDialingCode('+1 (2)99999-9999'));
    }

    public function testGenerateTakesTheDddFromTheTable(): void
    {
        // Index 0 is the first DDD of the table, 11; then the subscriber digits 0 to 7 after the fixed 9.
        RandomScript::use([0, 0, 1, 2, 3, 4, 5, 6, 7]);
        self::assertSame('11901234567', Phone::generate());
    }

    public function testTheLastDddOfTheTableCanBeDrawn(): void
    {
        Random::$source = static fn(int $min, int $max): int => $max;
        self::assertStringStartsWith((string) array_key_last(PhoneData::AREA_CODES) . '9', Phone::generate());
    }

    public function testGenerateFormatsTheMobileMask(): void
    {
        RandomScript::use([0, 0, 1, 2, 3, 4, 5, 6, 7]);
        self::assertSame('11 90123-4567', Phone::generate(formatted: true));
    }

    public function testGenerateIsAlwaysValidInBothForms(): void
    {
        for ($i = 0; $i < 100; $i++) {
            self::assertTrue(Phone::isValid(Phone::generate()));
            self::assertTrue(Phone::isValid(Phone::generate(formatted: true)));
        }
    }

    public function testLandlineAndMobileSplitByLength(): void
    {
        foreach (['1133333333', '(11) 3333-3333'] as $v) {
            self::assertTrue(Phone::isValidLandline($v), $v);
            self::assertFalse(Phone::isValidMobile($v), $v);
        }
        foreach (['11999999999', '(11) 99999-9999'] as $v) {
            self::assertTrue(Phone::isValidMobile($v), $v);
            self::assertFalse(Phone::isValidLandline($v), $v);
        }
        foreach (['', '1199999999', '11 55555-5555', '00 33333333', '+5511999999999'] as $v) {
            self::assertFalse(Phone::isValidLandline($v), $v);
            self::assertFalse(Phone::isValidMobile($v), $v);
        }
    }

    public function testServiceNumbersAreTenDigitsInTheCngSeries(): void
    {
        foreach (['3001234567', '303 123-4567', '(500) 123-4567', '8001234567', '900 1234567', "\n3001234567\n"] as $v) {
            self::assertTrue(Phone::isValidService($v), $v);
        }
        foreach (['', '300123456', '30012345678', '03001234567', '1001234567', '3011234567', '11 4444-4444', '+3001234567', '190', "\xff3001234567"] as $v) {
            self::assertFalse(Phone::isValidService($v), $v);
        }
    }

    public function testParseReturnsDigitsWithoutTheDddCheck(): void
    {
        self::assertSame('1144444444', Phone::parse('11 4444-4444'));
        self::assertSame('11988888888', Phone::parse('(11) 98888-8888'));
        self::assertSame('1144444444', Phone::parse(' 11-4444-4444 '));
        self::assertSame('1033333333', Phone::parse('10 3333-3333'));
    }

    public function testParseNamesEachFailingRule(): void
    {
        self::assertSame('phone.R2', $this->raised(fn() => Phone::parse('+55 11 99999-9999'), 'phone.parse'));
        self::assertSame('phone.R1', $this->raised(fn() => Phone::parse('11 9999999'), 'phone.parse'));
        self::assertSame('phone.R4', $this->raised(fn() => Phone::parse('11 55555-5555'), 'phone.parse'));
        self::assertSame('phone.R5', $this->raised(fn() => Phone::parse('1199999999'), 'phone.parse'));
    }

    /** The ranges change on 1 March 2027, and both days are inside their period (phone.R17, R19). */
    public function testAsOfPicksThePrefixesOfTheDay(): void
    {
        foreach ([['11 6333-3333', true, false], ['11 79999-9999', true, false], ['11 70099-9999', true, true], ['11 66666-6666', false, true]] as [$value, $before, $after]) {
            self::assertSame($before, Phone::isValid($value, asOf: '2027-02-28'), $value);
            self::assertSame($after, Phone::isValid($value, asOf: '2027-03-01'), $value);
            self::assertTrue(Phone::isValid($value), $value);
        }
    }

    public function testABadAsOfIsInvalidArgumentForAnyValue(): void
    {
        $calls = [
            'phone.isValid' => fn() => Phone::isValid('', asOf: '2027-02-30'),
            'phone.isValidLandline' => fn() => Phone::isValidLandline('', asOf: '2027-02-30'),
            'phone.isValidMobile' => fn() => Phone::isValidMobile('', asOf: '2027-02-30'),
        ];
        foreach ($calls as $fn => $call) {
            try {
                $call();
                self::fail($fn);
            } catch (BrasilInterfaceException $e) {
                self::assertSame([ErrorKind::InvalidArgument, $fn, 'asOf', 'C-OPT-2'], [$e->kind, $e->function, $e->field, $e->rule]);
            }
        }
    }
}
