<?php

declare(strict_types=1);

namespace BrasilInterface;

/**
 * Regular-regime CBS and IBS calculation per LC 214/2025 with HALF_EVEN rounding (ibsCbs.R1 to ibsCbs.R3).
 */
final class IbsCbs
{
    private const SCALE = 1_000_000;
    private const MAX_RATE = 1_000_000;

    /**
     * Computes the effective rate after reduction in 1/10000 of a percent with HALF_EVEN rounding (ibsCbs.R1, ibsCbs.R2).
     *
     * @throws BrasilInterfaceException invalid_input when either rate is not an integer in 0..1000000
     */
    public static function effectiveRate(mixed $nominalRate, mixed $reductionRate): int
    {
        if (!self::isValidRate($nominalRate) || !self::isValidRate($reductionRate)) {
            throw new BrasilInterfaceException(
                ErrorKind::InvalidInput,
                'ibsCbs.effectiveRate',
                'rates must be integers between 0 and 1000000',
                rule: 'ibsCbs.R1',
            );
        }

        return self::mulDivHalfEven($nominalRate, self::SCALE - $reductionRate);
    }

    /**
     * Computes regular-regime CBS and IBS (UF + Municipal) amounts in cents with HALF_EVEN rounding (ibsCbs.R1 to ibsCbs.R3).
     *
     * @throws BrasilInterfaceException invalid_input when baseCents < 0 or any rate is not an integer in 0..1000000
     */
    public static function calculate(
        mixed $baseCents,
        mixed $cbsRate,
        mixed $ibsUfRate,
        mixed $ibsMunRate,
        mixed $reductionRate,
    ): IbsCbsResult {
        if (
            !self::isValidBase($baseCents)
            || !self::isValidRate($cbsRate)
            || !self::isValidRate($ibsUfRate)
            || !self::isValidRate($ibsMunRate)
            || !self::isValidRate($reductionRate)
        ) {
            throw new BrasilInterfaceException(
                ErrorKind::InvalidInput,
                'ibsCbs.calculate',
                'baseCents must be >= 0 and rates must be integers between 0 and 1000000',
                rule: 'ibsCbs.R1',
            );
        }

        $cbsEff = self::mulDivHalfEven($cbsRate, self::SCALE - $reductionRate);
        $ibsUfEff = self::mulDivHalfEven($ibsUfRate, self::SCALE - $reductionRate);
        $ibsMunEff = self::mulDivHalfEven($ibsMunRate, self::SCALE - $reductionRate);

        $cbsCents = self::mulDivHalfEven($baseCents, $cbsEff);
        $ibsUfCents = self::mulDivHalfEven($baseCents, $ibsUfEff);
        $ibsMunCents = self::mulDivHalfEven($baseCents, $ibsMunEff);
        $ibsTotalCents = $ibsUfCents + $ibsMunCents;
        $totalCents = $cbsCents + $ibsTotalCents;

        return new IbsCbsResult($cbsCents, $ibsUfCents, $ibsMunCents, $ibsTotalCents, $totalCents);
    }

    /** @phpstan-assert-if-true int $value */
    private static function isValidRate(mixed $value): bool
    {
        return \is_int($value) && $value >= 0 && $value <= self::MAX_RATE;
    }

    /** @phpstan-assert-if-true int $value */
    private static function isValidBase(mixed $value): bool
    {
        return \is_int($value) && $value >= 0;
    }

    private static function mulDivHalfEven(int $a, int $b): int
    {
        $qa = \intdiv($a, self::SCALE);
        $ra = $a % self::SCALE;
        $prodRem = $ra * $b;
        $qRem = \intdiv($prodRem, self::SCALE);
        $r = $prodRem % self::SCALE;
        $q = $qa * $b + $qRem;
        $twice = $r * 2;
        if ($twice > self::SCALE || ($twice === self::SCALE && ($q % 2) !== 0)) {
            ++$q;
        }

        return $q;
    }
}
