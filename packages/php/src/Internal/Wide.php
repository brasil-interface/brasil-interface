<?php

declare(strict_types=1);

namespace BrasilInterface\Internal;

/**
 * Amounts in cents that do not fit an int. A number is its digits in base 10^9, the lowest first, so a product of two
 * of them plus the carries stays inside an int.
 *
 * @internal
 */
final class Wide
{
    private const BASE = 1_000_000_000;

    /**
     * The product of two non-negative ints.
     *
     * @return list<int>
     */
    public static function product(int $a, int $b): array
    {
        $right = self::limbs($b);
        $total = [];
        foreach (self::limbs($a) as $shift => $x) {
            $row = \array_fill(0, $shift, 0);
            $carry = 0;
            foreach ($right as $y) {
                $n = $x * $y + $carry;
                $row[] = $n % self::BASE;
                $carry = \intdiv($n, self::BASE);
            }
            $row[] = $carry;
            $total = self::sum($total, $row);
        }

        return $total;
    }

    /**
     * @param list<int> $a
     * @param list<int> $b
     * @return list<int>
     */
    public static function sum(array $a, array $b): array
    {
        $out = [];
        $carry = 0;
        for ($i = 0; $i < \count($a) || $i < \count($b); $i++) {
            $n = ($a[$i] ?? 0) + ($b[$i] ?? 0) + $carry;
            $out[] = $n % self::BASE;
            $carry = \intdiv($n, self::BASE);
        }
        $out[] = $carry;

        return $out;
    }

    /**
     * One third, rounded to the nearest cent.
     *
     * @param list<int> $a
     * @return list<int>
     */
    public static function third(array $a): array
    {
        $out = [];
        $rest = 0;
        foreach (\array_reverse(self::sum($a, [1])) as $limb) {
            $n = $rest * self::BASE + $limb;
            $out[] = \intdiv($n, 3);
            $rest = $n % 3;
        }

        return \array_reverse($out);
    }

    /**
     * The amount in reais, with two decimal places.
     *
     * @param list<int> $cents
     */
    public static function format(array $cents): string
    {
        $digits = '';
        foreach ($cents as $limb) {
            $digits = \sprintf('%09d', $limb) . $digits;
        }
        $reais = \ltrim(\substr($digits, 0, -2), '0');

        return ($reais === '' ? '0' : $reais) . '.' . \substr($digits, -2);
    }

    /**
     * The number as an int, held at the largest one.
     *
     * @param list<int> $a
     */
    public static function toInt(array $a): int
    {
        $n = 0;
        foreach (\array_reverse($a) as $limb) {
            if ($n > \intdiv(\PHP_INT_MAX - $limb, self::BASE)) {
                return \PHP_INT_MAX;
            }
            $n = $n * self::BASE + $limb;
        }

        return $n;
    }

    /** @return non-empty-list<int> */
    public static function limbs(int $n): array
    {
        return [$n % self::BASE, \intdiv($n, self::BASE) % self::BASE, \intdiv($n, self::BASE * self::BASE)];
    }
}
