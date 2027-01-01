<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\LegalDeadline;
use PHPUnit\Framework\TestCase;

final class LegalDeadlineTest extends TestCase
{
    public function testCountsCourtBusinessDaysInACivilDeadline(): void
    {
        self::assertSame('2026-03-23', LegalDeadline::getCivilDueDate('2026-03-02', 15, []));
        self::assertSame('2026-03-24', LegalDeadline::getCivilDueDate('2026-03-02', 15, ['2026-03-19', '2026-03-19']));
        self::assertSame('2026-07-10', LegalDeadline::getCivilDueDate('2026-07-08', 1, [], uf: 'SP'));
    }

    public function testSuspendsTheCountFrom20DecemberTo20January(): void
    {
        self::assertSame('2026-01-27', LegalDeadline::getCivilDueDate('2025-12-19', 5, []));
        self::assertSame('2026-01-23', LegalDeadline::getCriminalDueDate('2025-12-17', 5, []));
        self::assertSame('2025-12-22', LegalDeadline::getUrgentCriminalDueDate('2025-12-17', 5, []));
    }

    public function testAddsTheHolidaysOfTheFederalCourts(): void
    {
        // Carnival Monday, Holy Week, 11 August, 1 and 2 November, 20 December to 6 January.
        $cases = [
            ['2026-02-13', '2026-02-16', '2026-02-18'],
            ['2026-03-31', '2026-04-01', '2026-04-06'],
            ['2026-08-10', '2026-08-11', '2026-08-12'],
            ['2027-10-29', '2027-11-01', '2027-11-03'],
            ['2026-12-18', '2026-12-21', '2027-01-07'],
        ];
        foreach ($cases as [$date, $plain, $court]) {
            self::assertSame($plain, LegalDeadline::getUrgentCriminalDueDate($date, 1, []));
            self::assertSame($court, LegalDeadline::getUrgentCriminalDueDate($date, 1, [], federalCourt: true));
        }
    }

    public function testTheDaysOfTheFederalCourtsCountUnlessAsked(): void
    {
        self::assertSame('2025-08-11', LegalDeadline::getCivilDueDate('2025-08-08', 1, []));
        self::assertSame('2025-08-11', LegalDeadline::getCriminalDueDate('2025-08-08', 1, []));
    }

    public function testMovesACriminalOrAdministrativeDueDayThatIsNotABusinessDay(): void
    {
        self::assertSame('2026-03-09', LegalDeadline::getCriminalDueDate('2026-03-05', 3, []));
        self::assertSame('2026-04-22', LegalDeadline::getAdministrativeDueDate('2026-04-11', 10, []));
        self::assertSame('2026-03-13', LegalDeadline::getAdministrativeDueDate('2026-03-02', 10, ['2026-03-12']));
    }

    public function testChecksTheOptionsDaysClosedDaysAndDateInThatOrder(): void
    {
        foreach ($this->functions() as $fn) {
            $this->assertRaises(ErrorKind::InvalidArgument, 'C-NORM-9', fn() => $fn('x', 0, null, 'XX'));
            $this->assertRaises(ErrorKind::Unsupported, 'legalDeadline.R9', fn() => $fn('x', 1, [], 'ES'));
            foreach ([0, 1.5, '3', true, null] as $days) {
                $this->assertRaises(ErrorKind::InvalidArgument, 'legalDeadline.R2', fn() => $fn('x', $days, null));
            }
            // A value that is not a list, or an item that is not a real day, is a closedDays error.
            foreach ([null, '2026-03-02', ['2026-02-30'], [1], [null], ['a' => '2026-03-19']] as $closed) {
                $this->assertRaises(ErrorKind::InvalidArgument, 'legalDeadline.R3', fn() => $fn('x', 1, $closed));
            }
            $this->assertRaises(ErrorKind::InvalidInput, 'legalDeadline.R1', fn() => $fn('2026-02-30', 1, []));
        }
    }

    public function testRefusesADueDayAfter99991231AtOnceForAHugeCount(): void
    {
        foreach ($this->functions() as $fn) {
            foreach ([1, PHP_INT_MAX] as $days) {
                $this->assertRaises(ErrorKind::OutOfRange, 'legalDeadline.R14', fn() => $fn('9999-12-31', $days, []));
            }
        }
        self::assertSame('9999-12-31', LegalDeadline::getAdministrativeDueDate('9999-12-30', 1, []));
    }

    /** @return list<\Closure(string, mixed, mixed, ?string=): string> */
    private function functions(): array
    {
        return [
            LegalDeadline::getCivilDueDate(...),
            LegalDeadline::getCriminalDueDate(...),
            LegalDeadline::getUrgentCriminalDueDate(...),
            LegalDeadline::getAdministrativeDueDate(...),
        ];
    }

    private function assertRaises(ErrorKind $kind, string $rule, \Closure $call): void
    {
        try {
            $call();
        } catch (BrasilInterfaceException $e) {
            self::assertSame($kind, $e->kind);
            self::assertSame($rule, $e->rule);

            return;
        }
        self::fail("no error, expected {$rule}");
    }
}
