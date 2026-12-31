<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\IbsCbs;
use BrasilInterface\IbsCbsInput;
use BrasilInterface\IbsCbsResult;
use PHPUnit\Framework\TestCase;

final class IbsCbsTest extends TestCase
{
    public function testEffectiveRateAppliesReductionAndHalfEvenRounding(): void
    {
        self::assertSame(9000, IbsCbs::effectiveRate(9000, 0));
        self::assertSame(3600, IbsCbs::effectiveRate(9000, 600000));
        self::assertSame(2, IbsCbs::effectiveRate(3, 500000));
        self::assertSame(2, IbsCbs::effectiveRate(5, 500000));
        self::assertSame(0, IbsCbs::effectiveRate(9000, 1_000_000));
        self::assertSame(1_000_000, IbsCbs::effectiveRate(1_000_000, 0));
    }

    public function testEffectiveRateRejectsOutOfRangeAndNonInt(): void
    {
        foreach ([[-1, 0], [1_000_001, 0], [0, -1], [0, 1_000_001], [9000.0, 0], ['9000', 0]] as [$nominal, $reduction]) {
            try {
                IbsCbs::effectiveRate($nominal, $reduction);
                self::fail('expected BrasilInterfaceException');
            } catch (BrasilInterfaceException $e) {
                self::assertSame(ErrorKind::InvalidInput, $e->kind);
                self::assertSame('ibsCbs.effectiveRate', $e->function);
                self::assertSame('ibsCbs.R1', $e->rule);
            }
        }
    }

    public function testCalculateComputesTaxesAndTotals(): void
    {
        self::assertEquals(
            new IbsCbsResult(900, 100, 0, 100, 1000),
            IbsCbs::calculate(new IbsCbsInput(100000, 9000, 1000, 0, 0)),
        );
        self::assertEquals(
            new IbsCbsResult(3520, 4400, 2680, 7080, 10600),
            IbsCbs::calculate(new IbsCbsInput(100000, 88000, 110000, 67000, 600000)),
        );
        // Large baseCents that would overflow naive $baseCents * $eff on 64-bit signed int.
        $base = 10_000_000_000_000;
        self::assertEquals(
            new IbsCbsResult(90_000_000_000, 10_000_000_000, 0, 10_000_000_000, 100_000_000_000),
            IbsCbs::calculate(new IbsCbsInput($base, 9000, 1000, 0, 0)),
        );
        self::assertEquals(
            new IbsCbsResult(PHP_INT_MAX, 0, 0, 0, PHP_INT_MAX),
            IbsCbs::calculate(new IbsCbsInput(PHP_INT_MAX, 1_000_000, 0, 0, 0)),
        );
    }

    public function testCalculateRejectsOutOfRange(): void
    {
        $invalid = [
            [-1, 9000, 1000, 0, 0],
            [100000, -1, 1000, 0, 0],
            [100000, 9000, 1_000_001, 0, 0],
            [100000, 9000, 1000, -1, 0],
            [100000, 9000, 1000, 0, 1_000_001],
        ];
        foreach ($invalid as [$base, $cbs, $uf, $mun, $red]) {
            try {
                IbsCbs::calculate(new IbsCbsInput($base, $cbs, $uf, $mun, $red));
                self::fail('expected BrasilInterfaceException');
            } catch (BrasilInterfaceException $e) {
                self::assertSame(ErrorKind::InvalidInput, $e->kind);
                self::assertSame('ibsCbs.calculate', $e->function);
                self::assertSame('ibsCbs.R1', $e->rule);
            }
        }
    }

    public function testRegistryRejectsBadInput(): void
    {
        $call = \BrasilInterface\Generated\IbsCbsRegistry::calls()['ibsCbs.calculate'];
        foreach (['bad', (object) ['extra' => 1], (object) ['baseCents' => 'x']] as $arg) {
            try {
                $call([$arg], []);
                self::fail('expected BrasilInterfaceException');
            } catch (BrasilInterfaceException $e) {
                self::assertSame(ErrorKind::InvalidArgument, $e->kind);
            }
        }
    }
}
