<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Internal\Normalise;

/**
 * Rent adjusted by the accumulated change of a price index, by the method of the Banco Central (rent.R1 to R8).
 *
 * The product is exact: PHP has no big integers, so it is held as little-endian limbs of base 10^4, and nothing is a float.
 *
 * Text arguments are `string`: under `strict_types`, a value that is not a string raises `\TypeError` before the function runs (C-NORM-1).
 */
final class Rent
{
    private const AMOUNT = '/\A(?<whole>[0-9]+)(?:\.(?<cents>[0-9]{1,2}))?\z/';
    private const RATE = '/\A(?<sign>-?)(?<whole>[0-9]{1,3})(?:\.(?<places>[0-9]{1,10}))?\z/';
    /** 100%, in units of 10^-10 percent (R2). */
    private const ONE = 10 ** 12;
    private const LIMB = 10000;
    /** R8: the rent in centavos is below 10^14, so it has at most 14 digits. */
    private const LIMIT = 14;

    /**
     * The rent adjusted by the accumulated change of a price index (rent.R4). `$amount` is the rent of today, like `"1500.00"`.
     * `$monthlyRates` lists the change of each month in percent, like `"0.52"`, from 12 to 600 months; `bcbSgs.ipca` gives them for
     * the IPCA. A fall of the index lowers the rent (rent.R7).
     *
     * @param mixed $monthlyRates a list of strings, as `bcbSgs` gives them
     * @throws BrasilInterfaceException invalid_argument for bad `$monthlyRates`, invalid_input for a bad amount, out_of_range for a rent of one trillion or more
     */
    public static function adjust(string $amount, mixed $monthlyRates): RentAdjustment
    {
        $fn = 'rent.adjust';
        $factor = self::factor($fn, $monthlyRates);
        $text = Normalise::bounded($amount);
        if ($text === null || \preg_match(self::AMOUNT, $text, $m) !== 1) {
            throw new BrasilInterfaceException(ErrorKind::InvalidInput, $fn, "{$fn}: amount is not like 1234.5", rule: 'rent.R1');
        }
        $today = \ltrim($m['whole'] . \str_pad($m['cents'] ?? '', 2, '0'), '0');
        if (\strlen($today) > self::LIMIT) {
            throw self::tooBig($fn);
        }
        // The factor has 8 places and the centavos 2: dropping 2 limbs (8 digits) leaves the adjusted rent in centavos (rent.R6).
        $adjusted = self::digits(self::drop(self::times($factor, (int) $today), 2));
        if (\strlen($adjusted) > self::LIMIT) {
            throw self::tooBig($fn);
        }

        return new RentAdjustment(
            amount: self::decimal($adjusted, 2),
            factor: self::decimal(self::digits($factor), 8),
        );
    }

    /**
     * The accumulated factor in units of 10^-8, as limbs: the exact product of `1 + change / 100` (R4), rounded to 8 places (R5).
     *
     * @return list<int>
     */
    private static function factor(string $fn, mixed $monthlyRates): array
    {
        // Not a list: one null item, which is refused below as a change that is not one (R2).
        $rates = [null];
        if (\is_array($monthlyRates) && \array_is_list($monthlyRates)) {
            $rates = [];
            foreach ($monthlyRates as $value) {
                $rates[] = self::rate($value);
            }
        }
        if (\in_array(null, $rates, true)) {
            throw BrasilInterfaceException::badArgument($fn, 'monthlyRates', 'rent.R2', 'monthlyRates must be a list like 0.52');
        }
        $months = \count($rates);
        if ($months < 12 || $months > 600) {
            throw BrasilInterfaceException::badArgument($fn, 'monthlyRates', 'rent.R3', 'monthlyRates must have 12 to 600 months');
        }
        $product = [1];
        foreach ($rates as $rate) {
            $product = self::times($product, self::ONE + $rate);
        }

        // Each month adds 12 places (3 limbs) and the factor keeps 8, so drop 3 * months - 2 limbs.
        return self::drop($product, 3 * $months - 2);
    }

    /** A monthly change (R2) in units of 10^-10 percent, or null when it is not one. Items are not trimmed. */
    private static function rate(mixed $value): ?int
    {
        if (!\is_string($value) || \preg_match(self::RATE, $value, $m) !== 1) {
            return null;
        }
        $units = (int) ($m['sign'] . $m['whole'] . \str_pad($m['places'] ?? '', 10, '0'));

        return $units > -self::ONE ? $units : null;
    }

    /**
     * The limbs of `$limbs * $factor + $carry`, in base 10^4. Each limb times `$factor` plus the carry stays under 2^63,
     * as `$factor` is below 1.2 * 10^13 and each carry below `$factor`, or below 10^14 for the centavos.
     *
     * @param list<int> $limbs
     * @return list<int>
     */
    private static function times(array $limbs, int $factor, int $carry = 0): array
    {
        foreach ($limbs as $i => $limb) {
            $total = $limb * $factor + $carry;
            $limbs[$i] = $total % self::LIMB;
            $carry = \intdiv($total, self::LIMB);
        }
        for (; $carry > 0; $carry = \intdiv($carry, self::LIMB)) {
            $limbs[] = $carry % self::LIMB;
        }

        return $limbs;
    }

    /**
     * The limbs without the lowest `$k`, rounded half up: the highest limb dropped decides, as 5000 or more is half of 10^4 (R5, R6).
     *
     * @param list<int> $limbs
     * @return list<int>
     */
    private static function drop(array $limbs, int $k): array
    {
        return self::times(\array_slice($limbs, $k), 1, ($limbs[$k - 1] ?? 0) >= 5000 ? 1 : 0);
    }

    /**
     * The decimal digits of the limbs, without leading zeros, `0` for none.
     *
     * @param list<int> $limbs
     */
    private static function digits(array $limbs): string
    {
        $text = '';
        foreach (\array_reverse($limbs) as $limb) {
            $text .= \sprintf('%04d', $limb);
        }
        $digits = \ltrim($text, '0');

        return $digits === '' ? '0' : $digits;
    }

    /** The digits with a point before the last `$places` of them, like `1093.00`. */
    private static function decimal(string $digits, int $places): string
    {
        $padded = \str_pad($digits, $places + 1, '0', STR_PAD_LEFT);

        return \substr($padded, 0, -$places) . '.' . \substr($padded, -$places);
    }

    private static function tooBig(string $fn): BrasilInterfaceException
    {
        return new BrasilInterfaceException(ErrorKind::OutOfRange, $fn, "{$fn}: the rent is one trillion or more", rule: 'rent.R8');
    }
}
