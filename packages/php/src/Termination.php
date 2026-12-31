<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Internal\Isodate;
use BrasilInterface\Internal\Wide;

/**
 * Itemized CLT termination pay calculation aid for four settled contract endings
 * (termination.R1 to termination.R7). Not legal advice.
 */
final class Termination
{
    private const FN = 'termination.calculate';
    private const DECIMAL = '/\A(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?\z/';
    private const TERMINATION_TYPES = [
        'dismissal_without_cause',
        'dismissal_for_cause',
        'resignation',
        'mutual_agreement',
    ];
    private const NOTICE_MODES = ['worked', 'indemnified', 'waived'];

    /**
     * Computes itemized CLT termination pay components.
     *
     * @throws BrasilInterfaceException invalid_argument naming the first invalid field (termination.R1, termination.R2)
     */
    public static function calculate(TerminationInput $fields): TerminationResult
    {
        $gross = self::parseCents('grossSalary', $fields->grossSalary);
        $admDay = self::parseDate('admissionDate', $fields->admissionDate);
        $termDay = self::parseDate('terminationDate', $fields->terminationDate);
        if ($termDay < $admDay) {
            throw BrasilInterfaceException::badArgument(
                self::FN,
                'terminationDate',
                'termination.R1',
                'terminationDate must be on or after admissionDate',
            );
        }

        $ttype = $fields->terminationType;
        if (!\in_array($ttype, self::TERMINATION_TYPES, true)) {
            throw BrasilInterfaceException::badArgument(self::FN, 'terminationType', 'termination.R2', 'invalid terminationType');
        }
        $noticeMode = $fields->noticeMode;
        if (!\in_array($noticeMode, self::NOTICE_MODES, true)) {
            throw BrasilInterfaceException::badArgument(self::FN, 'noticeMode', 'termination.R2', 'invalid noticeMode');
        }

        $expVacPeriods = $fields->expiredVacationPeriods ?? 0;
        if ($expVacPeriods < 0) {
            throw BrasilInterfaceException::badArgument(
                self::FN,
                'expiredVacationPeriods',
                'termination.R1',
                'expiredVacationPeriods must be a non-negative integer',
            );
        }
        $fgtsBalance = $fields->fgtsBalance === null ? 0 : self::parseCents('fgtsBalance', $fields->fgtsBalance);

        $adm = Isodate::civil($admDay);
        $term = Isodate::civil($termDay);
        $sameMonth = $adm[0] === $term[0] && $adm[1] === $term[1];
        if ($term[2] === self::daysInMonth($term[0], $term[1]) && (!$sameMonth || $adm[2] === 1)) {
            $daysWorked = 30;
        } else {
            $daysWorked = $sameMonth ? \min($term[2] - $adm[2] + 1, 30) : \min($term[2], 30);
        }
        $salaryBalance = self::mulDivHalfUp($gross, $daysWorked, 30);

        $yrs = self::completedYears($adm, $term);
        $noticeDays = match ($ttype) {
            'dismissal_without_cause', 'mutual_agreement' => \min(90, 30 + 3 * $yrs),
            'resignation' => 30,
            default => 0,
        };

        $noticePay = 0;
        $effEndDay = $termDay;
        if ($noticeMode === 'indemnified' && $ttype === 'dismissal_without_cause') {
            $noticePay = self::mulDivHalfUp($gross, $noticeDays, 30);
            $effEndDay = $termDay + $noticeDays;
        } elseif ($noticeMode === 'indemnified' && $ttype === 'mutual_agreement') {
            $noticePay = self::mulDivHalfUp($gross, $noticeDays, 60);
            $effEndDay = $termDay + $noticeDays;
        }

        $thirteenth = 0;
        $propVac = 0;
        if ($ttype !== 'dismissal_for_cause') {
            $eff = Isodate::civil($effEndDay);
            $jan1Day = Isodate::fromCivil($term[0], 1, 1);
            $start13Day = $admDay > $jan1Day ? $admDay : $jan1Day;
            [$start13Y, $start13M] = Isodate::civil($start13Day);
            $curY = $start13Y;
            $curM = $start13M;
            $avos13 = 0;
            while ($curY < $eff[0] || ($curY === $eff[0] && $curM <= $eff[1])) {
                $mStartDay = $curY === $start13Y && $curM === $start13M ? $start13Day : Isodate::fromCivil($curY, $curM, 1);
                $mEndDay = $curY === $eff[0] && $curM === $eff[1]
                    ? $effEndDay
                    : Isodate::fromCivil($curY, $curM, self::daysInMonth($curY, $curM));
                if ($mEndDay - $mStartDay + 1 >= 15) {
                    $avos13++;
                }
                if ($curM === 12) {
                    $curY++;
                    $curM = 1;
                } else {
                    $curM++;
                }
            }
            $thirteenth = self::mulDivHalfUp($gross, $avos13, 12);

            $effYrs = self::completedYears($adm, $eff);
            $anniv = self::addYearsClamped($adm[0], $adm[1], $adm[2], $effYrs);
            $months = ($eff[0] - $anniv[0]) * 12 + ($eff[1] - $anniv[1]);
            if ($eff[2] < $anniv[2]) {
                $months--;
            }
            $ny = $anniv[0] + \intdiv($anniv[1] - 1 + $months, 12);
            $nm = (($anniv[1] - 1 + $months) % 12) + 1;
            $nd = \min($anniv[2], self::daysInMonth($ny, $nm));
            $remDays = $effEndDay - Isodate::fromCivil($ny, $nm, $nd) + 1;
            $avosVac = ($effYrs - $yrs) * 12 + $months + ($remDays >= 15 ? 1 : 0);
            $propVac = self::mulDivHalfUp($gross, $avosVac, 12);
        }

        $propVacThird = self::mulDivHalfUp($propVac, 1, 3);
        // The number of periods has no limit, so these three amounts may not fit an int.
        $expVac = Wide::product($gross, $expVacPeriods);
        $expVacThird = Wide::third($expVac);
        $others = Wide::limbs($salaryBalance + $noticePay + $thirteenth + $propVac + $propVacThird);
        $totalGross = Wide::sum($others, Wide::sum($expVac, $expVacThird));

        $fgtsFine = match ($ttype) {
            'dismissal_without_cause' => self::mulDivHalfUp($fgtsBalance, 40, 100),
            'mutual_agreement' => self::mulDivHalfUp($fgtsBalance, 20, 100),
            default => 0,
        };

        return new TerminationResult(
            salaryBalance: self::formatCents($salaryBalance),
            noticeDays: $noticeDays,
            noticePay: self::formatCents($noticePay),
            thirteenthProportional: self::formatCents($thirteenth),
            proportionalVacation: self::formatCents($propVac),
            proportionalVacationThird: self::formatCents($propVacThird),
            expiredVacation: Wide::format($expVac),
            expiredVacationThird: Wide::format($expVacThird),
            totalGross: Wide::format($totalGross),
            fgtsFine: self::formatCents($fgtsFine),
        );
    }

    private static function parseDate(string $field, string $value): int
    {
        $day = Isodate::parseDay($value);
        if ($day === null) {
            throw BrasilInterfaceException::badArgument(self::FN, $field, 'termination.R1', "{$field} must be a valid ISO date YYYY-MM-DD");
        }

        return $day;
    }

    private static function parseCents(string $field, string $value): int
    {
        if (\preg_match(self::DECIMAL, $value) !== 1) {
            throw BrasilInterfaceException::badArgument(
                self::FN,
                $field,
                'termination.R1',
                "{$field} must be a non-negative decimal with at most 2 decimal places",
            );
        }
        $parts = \explode('.', $value, 2);
        $frac = \str_pad($parts[1] ?? '', 2, '0');

        return (int) $parts[0] * 100 + (int) $frac;
    }

    private static function formatCents(int $cents): string
    {
        return \sprintf('%d.%02d', \intdiv($cents, 100), $cents % 100);
    }

    private static function mulDivHalfUp(int $amount, int $factor, int $den): int
    {
        $q = \intdiv($amount, $den);
        $r = $amount % $den;

        return $q * $factor + \intdiv($r * $factor + \intdiv($den, 2), $den);
    }

    private static function daysInMonth(int $y, int $m): int
    {
        if ($m === 2) {
            return ($y % 4 === 0 && $y % 100 !== 0) || $y % 400 === 0 ? 29 : 28;
        }

        return \in_array($m, [4, 6, 9, 11], true) ? 30 : 31;
    }

    /**
     * @param array{int, int, int} $adm
     * @param array{int, int, int} $end
     */
    private static function completedYears(array $adm, array $end): int
    {
        $y = $end[0] - $adm[0];
        if ($end[1] < $adm[1] || ($end[1] === $adm[1] && $end[2] < $adm[2])) {
            $y--;
        }

        return $y;
    }

    /** @return array{int, int, int} */
    private static function addYearsClamped(int $y, int $m, int $d, int $years): array
    {
        $ny = $y + $years;
        $maxD = self::daysInMonth($ny, $m);

        return [$ny, $m, $d > $maxD ? $maxD : $d];
    }
}
