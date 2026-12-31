<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Generated\PhoneData;
use BrasilInterface\Internal\Digits;
use BrasilInterface\Internal\Isodate;
use BrasilInterface\Internal\Normalise;
use BrasilInterface\Internal\Random;
use BrasilInterface\Internal\Steps;

/**
 * Brazilian phone numbers: a DDD from the table, then the subscriber (phone.R1 to phone.R19). `generate()` returns test data only.
 *
 * A value that is not a string raises the native `\TypeError` under strict types (C-NORM-1).
 */
final class Phone
{
    // Separators (C-NORM-3): parentheses, hyphen and space. `+` is never a separator (phone.R2).
    private const SEPARATORS = '() -';
    private const PATTERN = '/\A[0-9]{10,11}\z/';
    private const FIXED_MASK = 'dd dddd-dddd';
    private const MOBILE_MASK = 'dd ddddd-dddd';
    /** The series of CNG service numbers (phone.R15). */
    private const SERVICE_SERIES = ['300', '303', '500', '800', '900'];

    /**
     * Whether the value is a DDD from the table with a valid subscriber number (phone.R1 to R6, R8). Without `asOf` it
     * counts if it is valid before or after 1 March 2027 (phone.R17).
     *
     * @param string|null $asOf an ISO date: only the prefixes that hold on that day count (phone.R19)
     *
     * @throws BrasilInterfaceException invalid_argument when `asOf` is not an ISO date
     */
    public static function isValid(string $value, ?string $asOf = null): bool
    {
        return self::validKind('phone.isValid', $value, $asOf) !== null;
    }

    /**
     * Whether the value is a valid fixed number (phone.R13).
     *
     * @param string|null $asOf an ISO date: only the prefixes that hold on that day count (phone.R19)
     *
     * @throws BrasilInterfaceException invalid_argument when `asOf` is not an ISO date
     */
    public static function isValidLandline(string $value, ?string $asOf = null): bool
    {
        return self::validKind('phone.isValidLandline', $value, $asOf) === 'landline';
    }

    /**
     * Whether the value is a valid mobile number (phone.R14).
     *
     * @param string|null $asOf an ISO date: only the prefixes that hold on that day count (phone.R19)
     *
     * @throws BrasilInterfaceException invalid_argument when `asOf` is not an ISO date
     */
    public static function isValidMobile(string $value, ?string $asOf = null): bool
    {
        return self::validKind('phone.isValidMobile', $value, $asOf) === 'mobile';
    }

    /**
     * Whether the value is a CNG service number: 10 digits after trim and separators, in series 300, 303, 500, 800 or 900
     * (phone.R15). No DDD check; a 3-digit utility code is not one (phone.R16). Never throws.
     */
    public static function isValidService(string $value): bool
    {
        $s = Normalise::canonical($value, self::SEPARATORS, self::PATTERN);

        return $s !== null && \strlen($s) === 10 && \in_array(\substr($s, 0, 3), self::SERVICE_SERIES, true);
    }

    /**
     * `DD NNNN-NNNN` for a fixed number, `DD NNNNN-NNNN` for 9 digits. Checks the shape and the subscriber rule only,
     * not the DDD (phone.R10).
     *
     * @throws BrasilInterfaceException invalid_input when the value has the wrong shape or subscriber number
     */
    public static function format(string $value): string
    {
        return self::mask(self::shapeOk('phone.format', $value));
    }

    /**
     * The canonical form (digits only, DDD and subscriber) of a value that passes the shape and subscriber checks of
     * `format`, without the DDD check (phone.R11).
     *
     * @throws BrasilInterfaceException invalid_input for the same rules as `format`
     */
    public static function parse(string $value): string
    {
        return self::shapeOk('phone.parse', $value);
    }

    /**
     * Removes a leading `+55` and the blanks after it (phone.R9). Any other value comes back trimmed and unchanged.
     *
     * @throws BrasilInterfaceException invalid_input when the value is empty, or nothing is left after `+55`
     */
    public static function removeInternationalDialingCode(string $value): string
    {
        $t = Normalise::bounded($value) ?? '';
        $rest = \str_starts_with($t, '+55') ? Normalise::trim(\substr($t, 3)) : $t;
        if ($rest === '') {
            throw new BrasilInterfaceException(
                ErrorKind::InvalidInput,
                'phone.removeInternationalDialingCode',
                'phone.removeInternationalDialingCode: value is empty, or nothing is left after +55',
                rule: 'phone.R9',
            );
        }

        return $rest;
    }

    /**
     * A random mobile number: a DDD from the table and a subscriber starting with 9 (phone.R12). Test data only: a generated
     * number can belong to a real person.
     *
     * @param bool $formatted return the masked form
     */
    public static function generate(bool $formatted = false): string
    {
        $ddds = \array_keys(PhoneData::AREA_CODES);
        $s = $ddds[Random::int(0, \count($ddds) - 1)] . '9' . Digits::random(8, Digits::DIGITS);

        return $formatted ? self::mask($s) : $s;
    }

    /** The canonical form, or invalid_input naming phone.R2 for a symbol such as `+`, and phone.R1 for any other shape error. */
    private static function requireShape(string $fn, string $value): string
    {
        return Normalise::canonicalOrThrow($fn, $value, self::SEPARATORS, self::PATTERN, 'phone.R1', steps: new Steps('phone.R2', 'phone.R1', 'phone.R1'));
    }

    /** The canonical form of a value that passes the shape and the subscriber rule, or invalid_input for `$fn`. */
    private static function shapeOk(string $fn, string $value): string
    {
        $s = self::requireShape($fn, $value);
        if (self::kindOf($s) === null) {
            throw new BrasilInterfaceException(
                ErrorKind::InvalidInput,
                $fn,
                "{$fn}: subscriber shape is wrong",
                rule: \strlen($s) === 11 ? 'phone.R4' : 'phone.R5',
            );
        }

        return $s;
    }

    /** The kind of subscriber of a valid number (a known DDD and a prefix that holds), or null. Checks `asOf` first. */
    private static function validKind(string $fn, string $value, ?string $asOf): ?string
    {
        if ($asOf !== null && Isodate::parseDay($asOf) === null) {
            throw BrasilInterfaceException::badArgument($fn, 'asOf', 'C-OPT-2', 'asOf is not an ISO date');
        }
        $s = Normalise::canonical($value, self::SEPARATORS, self::PATTERN);

        return $s !== null && \array_key_exists(\substr($s, 0, 2), PhoneData::AREA_CODES) ? self::kindOf($s, $asOf) : null;
    }

    /**
     * The kind of subscriber of a canonical number, or null when no prefix fits (phone.R4, R5, R18). Only the prefixes that
     * hold on `$date` count, or every prefix without one (phone.R17).
     */
    private static function kindOf(string $s, ?string $date = null): ?string
    {
        foreach (PhoneData::SUBSCRIBERS as [$kind, $prefix, $from, $until]) {
            $fits = ($kind === 'landline') === (\strlen($s) === 10) && \str_starts_with(\substr($s, 2), $prefix);
            if ($fits && ($date === null || (($from ?? $date) <= $date && $date <= ($until ?? $date)))) {
                return $kind;
            }
        }

        return null;
    }

    /** The display mask: `DD NNNN-NNNN` for a fixed number, `DD NNNNN-NNNN` for 9 digits (phone.R10). */
    private static function mask(string $s): string
    {
        return Digits::mask(\strlen($s) === 10 ? self::FIXED_MASK : self::MOBILE_MASK, $s);
    }
}
