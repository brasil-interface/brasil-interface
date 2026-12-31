<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Internal;

/** CNPJ, CPF and NF-e key checks (cnpj.R7, cpf, nfeKey). This package does not import the core. */
final class DocumentNumbers
{
    /** The 14 characters of a valid CNPJ, letters included, else null. */
    public static function cnpjOf(#[\SensitiveParameter] string $value): ?string
    {
        return self::checked($value, [' ', '.', '/', '-'], '/\A[0-9A-Z]{12}[0-9]{2}\z/', 2, 8);
    }

    /** The 11 digits of a valid CPF, else null. */
    public static function cpfOf(#[\SensitiveParameter] string $value): ?string
    {
        return self::checked($value, [' ', '.', '-'], '/\A(?!([0-9])\1{10})[0-9]{11}\z/', 2, 10);
    }

    /** The 44 characters of a valid NF-e key, of any model, else null. */
    public static function nfeKeyOf(#[\SensitiveParameter] string $value): ?string
    {
        return self::checked($value, [' '], '/\A[0-9]{6}[0-9A-Z]{12}[0-9]{26}\z/', 1, 8);
    }

    /**
     * The value without its mask, in capital letters, when it has the shape and its last $digits characters are check digits.
     *
     * @param list<string>     $mask
     * @param non-empty-string $shape
     */
    private static function checked(#[\SensitiveParameter] string $value, array $mask, string $shape, int $digits, int $cycle): ?string
    {
        $text = Text::withinCap($value) ? \strtoupper(\str_replace($mask, '', Text::trimmed($value))) : '';
        if (\preg_match($shape, $text) !== 1) {
            return null;
        }
        for ($at = \strlen($text) - $digits; $at < \strlen($text); $at++) {
            if ((int) $text[$at] !== self::digit(\substr($text, 0, $at), $cycle)) {
                return null;
            }
        }

        return $text;
    }

    /** The mod-11 digit. Weights start at 2 on the right, and again after $cycle. */
    private static function digit(#[\SensitiveParameter] string $body, int $cycle): int
    {
        $total = 0;
        foreach (\str_split(\strrev($body)) as $i => $character) {
            $total += (\ord($character) - 48) * ($i % $cycle + 2);
        }

        // 11 and 10 are written 0.
        return (11 - $total % 11) % 11 % 10;
    }
}
