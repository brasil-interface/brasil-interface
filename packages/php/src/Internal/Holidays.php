<?php

declare(strict_types=1);

namespace BrasilInterface\Internal;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\Generated\DateData;

/**
 * The holiday rows and the business days that `Date` and `LegalDeadline` share. Not public API.
 */
final class Holidays
{
    /** Easter Sunday of a year, as a day (date.R11: Meeus, Jones and Butcher). */
    public static function easter(int $year): int
    {
        $a = $year % 19;
        $b = \intdiv($year, 100);
        $c = $year % 100;
        $g = \intdiv($b - \intdiv($b + 8, 25) + 1, 3);
        $h = (19 * $a + $b - \intdiv($b, 4) - $g + 15) % 30;
        $l = (32 + 2 * ($b % 4) + 2 * \intdiv($c, 4) - $h - $c % 4) % 7;
        $m = \intdiv($a + 11 * $h + 22 * $l, 451);
        $n = $h + $l - 7 * $m + 114;

        return Isodate::fromCivil($year, \intdiv($n, 31), $n % 31 + 1);
    }

    /**
     * The national rows and the UF's holiday rows. A UF with a row on hold is unsupported for every date (date.R7). `$rule` names
     * the rule of that error when a domain reads the rows.
     *
     * @return list<array{string, string, ?string, ?string, string, ?string}>
     */
    public static function rowsFor(string $fn, ?string $uf, string $rule = 'date.R7'): array
    {
        $scope = $uf === null ? 'BR' : Uf::of($fn, $uf);
        $rows = [];
        foreach (DateData::HOLIDAYS as $row) {
            if ($row[0] === 'BR' || $row[0] === $scope) {
                $rows[] = $row;
            }
        }
        if (\in_array('unsupported', \array_column($rows, 4), true)) {
            throw new BrasilInterfaceException(ErrorKind::Unsupported, $fn, "{$fn}: the holidays of {$scope} are on hold", rule: $rule);
        }

        return \array_values(\array_filter($rows, static fn(array $row): bool => $row[4] === 'holiday'));
    }

    /**
     * The ISO date a row gives in a year, or null when its law is not in force on that date (date.R5).
     *
     * @param array{string, string, ?string, ?string, string, ?string} $row
     */
    public static function dateOf(array $row, int $year): ?string
    {
        $date = Isodate::toIso(self::dayOfRule($row[1], $year));
        $from = $row[2] ?? $date;
        $until = $row[3] ?? $date;

        return $from <= $date && $date <= $until ? $date : null;
    }

    /**
     * The business-day test of one scope's rows (date.R17). `$closed` gives more days that close each year, as day numbers:
     * the court days of LegalDeadline. A year's holidays are read once, when a walk first reaches that year (DEC-261).
     *
     * @param list<array{string, string, ?string, ?string, string, ?string}> $rows
     * @param ?\Closure(int): list<int> $closed
     * @return \Closure(int): bool
     */
    public static function businessDays(array $rows, ?\Closure $closed = null): \Closure
    {
        $years = [];

        return static function (int $day) use ($rows, $closed, &$years): bool {
            $weekday = Isodate::weekday($day);
            if ($weekday === 0 || $weekday === 6) {
                return false;
            }
            $year = Isodate::civil($day)[0];
            if (!isset($years[$year])) {
                $years[$year] = [];
                foreach ($closed === null ? [] : $closed($year) as $extra) {
                    $years[$year][Isodate::toIso($extra)] = true;
                }
                foreach ($rows as $row) {
                    $date = self::dateOf($row, $year);
                    if ($date !== null) {
                        $years[$year][$date] = true;
                    }
                }
            }

            return !isset($years[$year][Isodate::toIso($day)]);
        };
    }

    /** The day a rule gives in a year: `MM-DD`, `easter+n`, `easter-n` or `date.R13`. */
    private static function dayOfRule(string $rule, int $year): int
    {
        if (\str_starts_with($rule, 'easter')) {
            return self::easter($year) + (int) \substr($rule, 6);
        }
        if ($rule === 'date.R13') {
            // SC, 25 November: a weekday moves to the next Sunday.
            $day = Isodate::fromCivil($year, 11, 25);
            $w = Isodate::weekday($day);

            return $w === 0 || $w === 6 ? $day : $day + 7 - $w;
        }

        return Isodate::fromCivil($year, (int) \substr($rule, 0, 2), (int) \substr($rule, 3));
    }
}
