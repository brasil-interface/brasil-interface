<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Internal\Wide;

/**
 * Monthly employee INSS contribution, withheld IRRF income tax, and employer FGTS deposit
 * using dated official tables (payroll.R1 to payroll.R7).
 */
final class Payroll
{
    private const DECIMAL_RE = '/\A(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?\z/';
    private const MONTH_RE = '/\A[0-9]{4}-(0[1-9]|1[0-2])\z/';

    private const INSS_TABLES = [
        [
            'validFrom' => '2026-01',
            'validUntil' => '2026-12',
            'act' => 'Portaria Interministerial MPS/MF nº 13/2026',
            'ceiling' => 847555,
            'brackets' => [
                ['lo' => 0, 'hi' => 162100, 'rateBps' => 750],
                ['lo' => 162100, 'hi' => 290284, 'rateBps' => 900],
                ['lo' => 290284, 'hi' => 435427, 'rateBps' => 1200],
                ['lo' => 435427, 'hi' => 847555, 'rateBps' => 1400],
            ],
        ],
    ];

    private const IRPF_TABLES = [
        [
            'validFrom' => '2026-01',
            'validUntil' => '2026-12',
            'act' => 'Lei nº 15.191/2025; Lei nº 15.270/2025',
            'dependentDeduction' => 18959,
            'simplifiedDiscount' => 60720,
            'brackets' => [
                ['upTo' => 242880, 'rateBps' => 0, 'parcel' => 0],
                ['upTo' => 282665, 'rateBps' => 750, 'parcel' => 18216],
                ['upTo' => 375105, 'rateBps' => 1500, 'parcel' => 39416],
                ['upTo' => 466468, 'rateBps' => 2250, 'parcel' => 67549],
                ['upTo' => null, 'rateBps' => 2750, 'parcel' => 90873],
            ],
            'reductionZeroUpTo' => 500000,
            'reductionMax' => 31289,
            'reductionFadeUpTo' => 735000,
            'reductionIntercept' => 97862,
            'reductionSlopeNum' => 133145,
            'reductionSlopeDen' => 1000000,
        ],
    ];

    /**
     * Computes the progressive employee INSS contribution for a reference month.
     *
     * @throws BrasilInterfaceException invalid_argument when grossSalary or month is malformed
     * @throws BrasilInterfaceException out_of_range when no official INSS table covers month
     */
    public static function calculateInss(InssInput $fields): InssResult
    {
        return self::inssWithFn('payroll.calculateInss', $fields);
    }

    /**
     * Computes monthly withheld IRRF income tax, including automatic simplified discount and Lei nº 15.270/2025 reduction.
     *
     * @throws BrasilInterfaceException invalid_argument when an input field is malformed
     * @throws BrasilInterfaceException out_of_range when no official table covers month
     */
    public static function calculateIrpf(IrpfInput $fields): IrpfResult
    {
        return self::irpfWithFn('payroll.calculateIrpf', $fields);
    }

    /**
     * Computes the monthly employer FGTS deposit (8% standard or 2% apprentice).
     *
     * @throws BrasilInterfaceException invalid_argument when grossSalary or category is invalid
     */
    public static function calculateFgts(FgtsInput $fields): FgtsResult
    {
        return self::fgtsWithFn('payroll.calculateFgts', $fields, 'category');
    }

    /**
     * Computes INSS, IRRF, net salary, and employer FGTS deposit for a monthly salary.
     *
     * @throws BrasilInterfaceException invalid_argument when an input field is malformed
     * @throws BrasilInterfaceException out_of_range when no official table covers month
     */
    public static function calculateSalary(SalaryInput $fields): SalaryResult
    {
        $fn = 'payroll.calculateSalary';
        $gross = self::parseCents($fn, 'grossSalary', $fields->grossSalary);
        $month = self::parseMonth($fn, $fields->month);
        self::parseDeductions($fn, null, $fields->dependents, $fields->alimony, $fields->otherDeductions);
        $grossFormatted = self::formatCents($gross);
        $fgtsRes = self::fgtsWithFn(
            $fn,
            new FgtsInput(grossSalary: $grossFormatted, category: $fields->fgtsCategory),
            'fgtsCategory',
        );
        $inssRes = self::inssWithFn($fn, new InssInput(grossSalary: $grossFormatted, month: $month));
        $irpfRes = self::irpfWithFn($fn, new IrpfInput(
            grossSalary: $grossFormatted,
            month: $month,
            inss: $inssRes->contribution,
            dependents: $fields->dependents,
            alimony: $fields->alimony,
            otherDeductions: $fields->otherDeductions,
        ));
        $inssCents = self::parseCents($fn, 'inss', $inssRes->contribution);
        $irpfCents = self::parseCents($fn, 'irpf', $irpfRes->tax);
        $netCents = $gross - $inssCents - $irpfCents;

        return new SalaryResult(
            grossSalary: $grossFormatted,
            inss: $inssRes->contribution,
            irpf: $irpfRes->tax,
            netSalary: self::formatCents($netCents),
            fgts: $fgtsRes->deposit,
        );
    }

    private static function inssWithFn(string $fn, InssInput $input): InssResult
    {
        $gross = self::parseCents($fn, 'grossSalary', $input->grossSalary);
        $month = self::parseMonth($fn, $input->month);
        $table = self::findInssTable($fn, $month);
        $inss = self::computeInssCents($gross, $table);
        $contribution = $inss['contribution'];
        $base = $inss['base'];
        $effectiveRate = $gross === 0 ? 0 : self::divHalfUp($contribution * 10000, $gross);

        return new InssResult(
            contribution: self::formatCents($contribution),
            contributionBase: self::formatCents($base),
            ceiling: self::formatCents($table['ceiling']),
            effectiveRate: self::formatCents($effectiveRate),
            act: $table['act'],
        );
    }

    /**
     * The deductions, checked in the order of the fields.
     *
     * @return array{?int, int, int, int} inss, dependents, alimony and otherDeductions
     */
    private static function parseDeductions(string $fn, ?string $inss, ?int $dependents, ?string $alimony, ?string $otherDeductions): array
    {
        $inssCents = $inss === null ? null : self::parseCents($fn, 'inss', $inss);
        if (($dependents ?? 0) < 0) {
            throw BrasilInterfaceException::badArgument($fn, 'dependents', 'payroll.R5', 'dependents must be a non-negative integer');
        }

        return [
            $inssCents,
            $dependents ?? 0,
            $alimony === null ? 0 : self::parseCents($fn, 'alimony', $alimony),
            $otherDeductions === null ? 0 : self::parseCents($fn, 'otherDeductions', $otherDeductions),
        ];
    }

    private static function irpfWithFn(string $fn, IrpfInput $input): IrpfResult
    {
        $gross = self::parseCents($fn, 'grossSalary', $input->grossSalary);
        $month = self::parseMonth($fn, $input->month);
        [$parsedInss, $dependents, $alimony, $otherDeductions] = self::parseDeductions(
            $fn,
            $input->inss,
            $input->dependents,
            $input->alimony,
            $input->otherDeductions,
        );
        $inssCents = $parsedInss ?? self::computeInssCents($gross, self::findInssTable($fn, $month))['contribution'];
        $table = self::findIrpfTable($fn, $month);

        // The number of dependents has no limit, so the sum may not fit an int. Past the salary its size changes no tax.
        $legal = Wide::sum(
            Wide::product($dependents, $table['dependentDeduction']),
            Wide::limbs($inssCents + $alimony + $otherDeductions),
        );
        $legalDeductions = Wide::toInt($legal);
        $usedSimplified = $table['simplifiedDiscount'] > $legalDeductions;
        $deductionUsed = $usedSimplified ? $table['simplifiedDiscount'] : $legalDeductions;
        $taxableBase = $gross > $deductionUsed ? $gross - $deductionUsed : 0;

        $taxBeforeReduction = 0;
        foreach ($table['brackets'] as $bracket) {
            if ($bracket['upTo'] === null || $taxableBase <= $bracket['upTo']) {
                $scaled = \intdiv($taxableBase, 10000) * $bracket['rateBps']
                    + self::divHalfUp(($taxableBase % 10000) * $bracket['rateBps'], 10000);
                $raw = $scaled - $bracket['parcel'];
                $taxBeforeReduction = $raw > 0 ? $raw : 0;
                break;
            }
        }

        $reduction = 0;
        if ($gross <= $table['reductionZeroUpTo']) {
            $reduction = $taxBeforeReduction < $table['reductionMax'] ? $taxBeforeReduction : $table['reductionMax'];
        } elseif ($gross <= $table['reductionFadeUpTo']) {
            $interceptScaled = $table['reductionIntercept'] * $table['reductionSlopeDen'];
            $grossScaled = $gross * $table['reductionSlopeNum'];
            $rawReduction = self::divHalfUp(\max(0, $interceptScaled - $grossScaled), $table['reductionSlopeDen']);
            $reduction = $taxBeforeReduction < $rawReduction ? $taxBeforeReduction : $rawReduction;
        }

        $tax = $taxBeforeReduction - $reduction;

        return new IrpfResult(
            tax: self::formatCents($tax),
            taxBeforeReduction: self::formatCents($taxBeforeReduction),
            reduction: self::formatCents($reduction),
            taxableBase: self::formatCents($taxableBase),
            deductionUsed: $usedSimplified ? self::formatCents($deductionUsed) : Wide::format($legal),
            usedSimplified: $usedSimplified,
            act: $table['act'],
        );
    }

    private static function fgtsWithFn(string $fn, FgtsInput $input, string $categoryField): FgtsResult
    {
        $gross = self::parseCents($fn, 'grossSalary', $input->grossSalary);
        $category = $input->category ?? 'standard';
        if ($category !== 'standard' && $category !== 'apprentice') {
            throw BrasilInterfaceException::badArgument(
                $fn,
                $categoryField,
                'payroll.R6',
                "{$categoryField} must be 'standard' or 'apprentice'",
            );
        }
        $ratePct = $category === 'apprentice' ? 2 : 8;
        $deposit = \intdiv($gross * $ratePct, 100); // truncated to 2 decimal places

        return new FgtsResult(
            deposit: self::formatCents($deposit),
            rate: self::formatCents($ratePct * 100),
            act: 'Lei nº 8.036/1990, art. 15',
        );
    }

    private static function parseCents(string $fn, string $field, string $value): int
    {
        if (\preg_match(self::DECIMAL_RE, $value) !== 1) {
            throw BrasilInterfaceException::badArgument(
                $fn,
                $field,
                'payroll.R1',
                "{$field} must be a non-negative decimal with at most 2 decimal places",
            );
        }
        $parts = \explode('.', $value, 2);
        $intPart = (int) $parts[0];
        $fracPart = (int) \str_pad($parts[1] ?? '', 2, '0', STR_PAD_RIGHT);

        return $intPart * 100 + $fracPart;
    }

    private static function formatCents(int $cents): string
    {
        return \sprintf('%d.%02d', \intdiv($cents, 100), $cents % 100);
    }

    private static function divHalfUp(int $num, int $den): int
    {
        return \intdiv($num + \intdiv($den, 2), $den);
    }

    private static function parseMonth(string $fn, string $value): string
    {
        if (\preg_match(self::MONTH_RE, $value) !== 1) {
            throw BrasilInterfaceException::badArgument(
                $fn,
                'month',
                'payroll.R2',
                'month must be in YYYY-MM format',
            );
        }

        return $value;
    }

    /** @return array{validFrom: string, validUntil: string, act: string, ceiling: int, brackets: list<array{lo: int, hi: int, rateBps: int}>} */
    private static function findInssTable(string $fn, string $month): array
    {
        foreach (self::INSS_TABLES as $table) {
            if ($month >= $table['validFrom'] && $month <= $table['validUntil']) {
                return $table;
            }
        }

        throw new BrasilInterfaceException(
            ErrorKind::OutOfRange,
            $fn,
            "{$fn}: no official INSS table for month {$month}",
            rule: 'payroll.R3',
        );
    }

    /**
     * @return array{
     *     validFrom: string,
     *     validUntil: string,
     *     act: string,
     *     dependentDeduction: int,
     *     simplifiedDiscount: int,
     *     brackets: list<array{upTo: ?int, rateBps: int, parcel: int}>,
     *     reductionZeroUpTo: int,
     *     reductionMax: int,
     *     reductionFadeUpTo: int,
     *     reductionIntercept: int,
     *     reductionSlopeNum: int,
     *     reductionSlopeDen: int,
     * }
     */
    private static function findIrpfTable(string $fn, string $month): array
    {
        foreach (self::IRPF_TABLES as $table) {
            if ($month >= $table['validFrom'] && $month <= $table['validUntil']) {
                return $table;
            }
        }

        throw new BrasilInterfaceException(
            ErrorKind::OutOfRange,
            $fn,
            "{$fn}: no official IRPF table for month {$month}",
            rule: 'payroll.R3',
        );
    }

    /**
     * @param array{validFrom: string, validUntil: string, act: string, ceiling: int, brackets: list<array{lo: int, hi: int, rateBps: int}>} $table
     * @return array{contribution: int, base: int}
     */
    private static function computeInssCents(int $grossCents, array $table): array
    {
        $base = $grossCents < $table['ceiling'] ? $grossCents : $table['ceiling'];
        $total = 0;
        foreach ($table['brackets'] as $bracket) {
            if ($base > $bracket['lo']) {
                $slice = ($base < $bracket['hi'] ? $base : $bracket['hi']) - $bracket['lo'];
                $total += \intdiv($slice * $bracket['rateBps'], 10000); // truncated to 2 decimal places
            }
        }

        return ['contribution' => $total, 'base' => $base];
    }
}
