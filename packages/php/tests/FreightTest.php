<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\Freight;
use BrasilInterface\FreightInput;
use BrasilInterface\FreightResult;
use BrasilInterface\Generated\FreightRegistry;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

final class FreightTest extends TestCase
{
    private static function trip(
        string $date = '2026-10-15',
        string $table = 'A',
        string $cargo = 'granel_solido',
        int $axles = 7,
        string $distanceKm = '300',
        ?string $emptyReturnKm = null,
    ): FreightInput {
        return new FreightInput($date, $table, $cargo, $axles, $distanceKm, $emptyReturnKm);
    }

    public function testGivesTheFloorAndTheCoefficientsUsed(): void
    {
        self::assertEquals(
            new FreightResult('3289.82', '8.2316', '820.34', 7, 'Portaria SUROC nº 22/2026', '2026-09-30', '2027-01-20'),
            Freight::calculate(self::trip()),
        );
    }

    public function testAdds92PercentOfTheDistanceCostOfAnEmptyReturn(): void
    {
        self::assertSame('5561.74', Freight::calculate(self::trip(emptyReturnKm: '300'))->floor);
        self::assertSame('3289.82', Freight::calculate(self::trip(emptyReturnKm: '0'))->floor);
    }

    public function testReadsTheDecimalPlacesOfADistance(): void
    {
        self::assertSame('1836.12', Freight::calculate(self::trip(distanceKm: '123.4'))->floor);
        self::assertSame('820.35', Freight::calculate(self::trip(distanceKm: '0.001'))->floor);
    }

    public function testRoundsATieUp(): void
    {
        self::assertSame('709.91', Freight::calculate(self::trip(axles: 3, distanceKm: '30'))->floor);
    }

    public function testStaysExactAtTheLongestDistances(): void
    {
        self::assertSame('15805492.32', Freight::calculate(self::trip(distanceKm: '999999.999', emptyReturnKm: '999999.999'))->floor);
    }

    public function testUsesTheNextLowerAxleColumn(): void
    {
        self::assertSame(2, Freight::calculate(self::trip(axles: 2))->axles);
        self::assertSame(7, Freight::calculate(self::trip(axles: 8))->axles);
        self::assertSame(9, Freight::calculate(self::trip(axles: 9))->axles);
        self::assertSame(9, Freight::calculate(self::trip(axles: 12))->axles);
        self::assertSame(4, Freight::calculate(self::trip(table: 'B', axles: 3))->axles);
        self::assertSame(6, Freight::calculate(self::trip(cargo: 'carga_granel_pressurizada'))->axles);
    }

    public function testAcceptsTheFirstAndTheLastDayOfTheTable(): void
    {
        self::assertSame('3289.82', Freight::calculate(self::trip(date: '2026-09-30'))->floor);
        self::assertSame('3289.82', Freight::calculate(self::trip(date: '2027-01-20'))->floor);
    }

    /** @return iterable<string, array{FreightInput, ErrorKind, string, ?string}> */
    public static function refused(): iterable
    {
        $argument = ErrorKind::InvalidArgument;
        yield 'date that does not exist' => [self::trip(date: '2026-02-30'), ErrorKind::InvalidInput, 'freight.R1', null];
        yield 'zero distance' => [self::trip(distanceKm: '0'), $argument, 'freight.R2', 'distanceKm'];
        yield 'distance with a comma' => [self::trip(distanceKm: '12,5'), $argument, 'freight.R2', 'distanceKm'];
        yield 'distance with a line break' => [self::trip(distanceKm: "300\n"), $argument, 'freight.R2', 'distanceKm'];
        yield 'negative empty return' => [self::trip(emptyReturnKm: '-1'), $argument, 'freight.R2', 'emptyReturnKm'];
        yield 'day before the table' => [self::trip(date: '2026-09-29'), ErrorKind::OutOfRange, 'freight.R3', null];
        yield 'day after the table' => [self::trip(date: '2027-01-21'), ErrorKind::OutOfRange, 'freight.R3', null];
        yield 'one axle' => [self::trip(axles: 1), $argument, 'freight.R4', 'axles'];
        yield 'unknown table' => [self::trip(table: 'E'), $argument, 'freight.R5', 'table'];
        yield 'unknown cargo' => [self::trip(cargo: 'madeira'), $argument, 'freight.R5', 'cargo'];
        yield 'date before distance' => [self::trip(date: '', distanceKm: '0'), ErrorKind::InvalidInput, 'freight.R1', null];
        yield 'distance before table day' => [self::trip(date: '2026-09-29', distanceKm: '0'), $argument, 'freight.R2', 'distanceKm'];
        yield 'table day before axles' => [self::trip(date: '2026-09-29', axles: 1), ErrorKind::OutOfRange, 'freight.R3', null];
        yield 'axles before table' => [self::trip(table: 'E', axles: 1), $argument, 'freight.R4', 'axles'];
        yield 'table before cargo' => [self::trip(table: 'E', cargo: 'madeira'), $argument, 'freight.R5', 'table'];
    }

    #[DataProvider('refused')]
    public function testRefuses(FreightInput $trip, ErrorKind $kind, string $rule, ?string $field): void
    {
        try {
            Freight::calculate($trip);
            self::fail('expected BrasilInterfaceException');
        } catch (BrasilInterfaceException $e) {
            self::assertSame($kind, $e->kind);
            self::assertSame('freight.calculate', $e->function);
            self::assertSame($rule, $e->rule);
            self::assertSame($field, $e->field);
        }
    }

    public function testRegistryRejectsBadInput(): void
    {
        $call = FreightRegistry::calls()['freight.calculate'];
        foreach ([['trip', 'fields'], [(object) ['axels' => 7], 'axels'], [(object) ['date' => 1], 'date']] as [$arg, $field]) {
            try {
                $call([$arg], []);
                self::fail('expected BrasilInterfaceException');
            } catch (BrasilInterfaceException $e) {
                self::assertSame(ErrorKind::InvalidArgument, $e->kind);
                self::assertSame($field, $e->field);
            }
        }
    }
}
