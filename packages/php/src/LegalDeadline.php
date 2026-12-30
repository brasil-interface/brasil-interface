<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Internal\Holidays;
use BrasilInterface\Internal\Isodate;

/**
 * The day a deadline in days falls due: the CPC and the CLT (business days), the CPP (calendar days) and Lei 9.784/1999 (legalDeadline.R1 to R14).
 * Dates are ISO text (C-SIG-10). `$days` and `$closedDays` are `mixed`, so a value of another type is checked here (R2, R3), as in `Date`.
 */
final class LegalDeadline
{
    /**
     * The due day of a deadline in court business days, under the CPC and the CLT (legalDeadline.R7). The start day `$date` is not counted,
     * and 20 December to 20 January suspends the count. `$closedDays` lists the days without court hours that federal and state law do not
     * set: municipal holidays, optional days off, suspensions. Pass `[]` for none.
     *
     * @throws BrasilInterfaceException invalid_input when `$date` is not a real day
     * @throws BrasilInterfaceException invalid_argument when `$days` is not a whole number of 1 or more, `$closedDays` is not a list of dates, or `$uf` is not a UF
     * @throws BrasilInterfaceException unsupported when `$uf` has a holiday row on hold
     * @throws BrasilInterfaceException out_of_range when the due day is after 9999-12-31
     */
    public static function getCivilDueDate(string $date, mixed $days, mixed $closedDays, ?string $uf = null, bool $federalCourt = false): string
    {
        $fn = 'legalDeadline.getCivilDueDate';
        $business = self::courtCalendar($fn, $uf, $federalCourt);
        [$start, $days, $closed] = self::read($fn, $date, $days, $closedDays);
        $open = static fn(int $day): bool => self::outsideRecess($day) && $business($day) && !isset($closed[$day]);

        return Isodate::toIso(self::nth($fn, $start, $days, $open));
    }

    /**
     * The due day of a deadline in calendar days, under the CPP (legalDeadline.R10, R11). It starts on the first day with court hours after `$date`,
     * and a due day without court hours moves to the next one that has them. 20 December to 20 January suspends the count.
     * `$closedDays` and the errors are those of {@see getCivilDueDate}.
     *
     * @throws BrasilInterfaceException invalid_input, invalid_argument, unsupported or out_of_range, as in {@see getCivilDueDate}
     */
    public static function getCriminalDueDate(string $date, mixed $days, mixed $closedDays, ?string $uf = null, bool $federalCourt = false): string
    {
        return self::criminal('legalDeadline.getCriminalDueDate', $date, $days, $closedDays, $uf, $federalCourt, true);
    }

    /**
     * The due day of an urgent criminal deadline (legalDeadline.R8). It counts as {@see getCriminalDueDate} does, but 20 December to 20 January
     * does not suspend it: the exceptions of CPP art. 798-A, a defendant in custody, Lei Maria da Penha and urgent measures.
     * `$closedDays` and the errors are those of {@see getCivilDueDate}.
     *
     * @throws BrasilInterfaceException invalid_input, invalid_argument, unsupported or out_of_range, as in {@see getCivilDueDate}
     */
    public static function getUrgentCriminalDueDate(string $date, mixed $days, mixed $closedDays, ?string $uf = null, bool $federalCourt = false): string
    {
        return self::criminal('legalDeadline.getUrgentCriminalDueDate', $date, $days, $closedDays, $uf, $federalCourt, false);
    }

    /**
     * The due day of a deadline in calendar days, under Lei 9.784/1999, the federal administrative procedure (legalDeadline.R12).
     * Nothing suspends it, and a due day that is not a business day moves to the next one. `$closedDays` and the errors are those of
     * {@see getCivilDueDate}.
     */
    public static function getAdministrativeDueDate(string $date, mixed $days, mixed $closedDays, ?string $uf = null): string
    {
        $fn = 'legalDeadline.getAdministrativeDueDate';
        $business = Holidays::businessDays(Holidays::rowsFor($fn, $uf, 'legalDeadline.R9'));
        [$start, $days, $closed] = self::read($fn, $date, $days, $closedDays);
        $last = self::nth($fn, $start, $days, static fn(): bool => true);
        $open = static fn(int $day): bool => $business($day) && !isset($closed[$day]);

        return Isodate::toIso(self::nth($fn, $last - 1, 1, $open));
    }

    /** The count of both criminal functions: `$recess` is whether 20 December to 20 January suspends it (R8). */
    private static function criminal(string $fn, string $date, mixed $days, mixed $closedDays, ?string $uf, bool $federalCourt, bool $recess): string
    {
        $business = self::courtCalendar($fn, $uf, $federalCourt);
        [$start, $days, $closed] = self::read($fn, $date, $days, $closedDays);
        $counts = static fn(int $day): bool => !$recess || self::outsideRecess($day);
        $open = static fn(int $day): bool => $counts($day) && $business($day) && !isset($closed[$day]);
        $last = self::nth($fn, self::nth($fn, $start, 1, $open), $days - 1, $counts);

        return Isodate::toIso(self::nth($fn, $last - 1, 1, $open));
    }

    /**
     * The court business days of the options (R5, R6, R9), before `$closedDays`.
     *
     * @return \Closure(int): bool
     */
    private static function courtCalendar(string $fn, ?string $uf, bool $federal): \Closure
    {
        return Holidays::businessDays(
            Holidays::rowsFor($fn, $uf, 'legalDeadline.R9'),
            static fn(int $year): array => self::courtHolidays($year, $federal),
        );
    }

    /**
     * The days of a year that close every court (R5) and, with `$federal`, the federal and superior courts (R6).
     *
     * @return list<int>
     */
    private static function courtHolidays(int $year, bool $federal): array
    {
        $sunday = Holidays::easter($year);
        $days = [$sunday - 47, Isodate::fromCivil($year, 12, 8)];
        if ($federal) {
            $days = [
                ...$days,
                $sunday - 48,
                Isodate::fromCivil($year, 8, 11),
                Isodate::fromCivil($year, 11, 1),
                Isodate::fromCivil($year, 11, 2),
                ...\range($sunday - 4, $sunday),
                ...\range(Isodate::fromCivil($year, 1, 1), Isodate::fromCivil($year, 1, 6)),
                ...\range(Isodate::fromCivil($year, 12, 20), Isodate::fromCivil($year, 12, 31)),
            ];
        }

        return $days;
    }

    /** Whether a day is outside 20 December to 20 January (R8). */
    private static function outsideRecess(int $day): bool
    {
        $monthDay = \substr(Isodate::toIso($day), 5);

        return $monthDay > '01-20' && $monthDay < '12-20';
    }

    /**
     * The start day, the count and the closed days, checked in the order of C-SIG-12: `$days` (R2), `$closedDays` (R3), `$date` (R1).
     * The closed days come back as day numbers, as keys.
     *
     * @return array{int, int, array<int, true>}
     */
    private static function read(string $fn, string $date, mixed $days, mixed $closedDays): array
    {
        if (!\is_int($days) || $days < 1) {
            throw BrasilInterfaceException::badArgument($fn, 'days', 'legalDeadline.R2', 'days must be a whole number, 1 or more');
        }
        $parsed = \is_array($closedDays) && \array_is_list($closedDays) ? \array_map(Isodate::parseDay(...), $closedDays) : [null];
        if (\in_array(null, $parsed, true)) {
            throw BrasilInterfaceException::badArgument($fn, 'closedDays', 'legalDeadline.R3', 'closedDays must be a list of dates');
        }
        $start = Isodate::parseDay($date);
        if ($start === null) {
            throw new BrasilInterfaceException(ErrorKind::InvalidInput, $fn, "{$fn}: the date is not a real day", rule: 'legalDeadline.R1');
        }

        return [$start, $days, \array_fill_keys($parsed, true)];
    }

    /**
     * The n-th day after `$from` that counts, or `$from` when `$n` is 0.
     *
     * @param \Closure(int): bool $counts
     */
    private static function nth(string $fn, int $from, int $n, \Closure $counts): int
    {
        $last = Isodate::fromCivil(9999, 12, 31);
        $day = $from;
        $left = $n;
        // Each day that counts is at least one day away, so a huge n answers at once.
        while ($left > 0) {
            $day++;
            if ($left > $last - $day + 1) {
                throw new BrasilInterfaceException(ErrorKind::OutOfRange, $fn, "{$fn}: the due day is after 9999-12-31", rule: 'legalDeadline.R14');
            }
            if ($counts($day)) {
                $left--;
            }
        }

        return $day;
    }
}
