<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Internal\Normalise;

/**
 * National NFS-e DPS 45-character identifier (`TSIdDPS`, v1.01 and v1.02; nfseDps.R1 to nfseDps.R3).
 */
final class NfseDps
{
    private const SEPARATORS = ' ';
    private const PATTERN = '/\ADPS[0-9]{7}(?:1000[0-9]{11}|2[0-9A-Z]{14})[0-9]{20}\z/';

    /** Whether the value is a valid 45-char NFS-e DPS identifier (nfseDps.R1). */
    public static function isValidId(string $value): bool
    {
        return Normalise::canonical($value, self::SEPARATORS, self::PATTERN, upper: true) !== null;
    }

    /**
     * Parses a valid 45-char DPS identifier into its fields (nfseDps.R1, nfseDps.R2).
     *
     * @throws BrasilInterfaceException invalid_input when the value is not a valid DPS identifier (nfseDps.R1)
     */
    public static function parseId(string $value): NfseDpsIdInfo
    {
        $s = Normalise::canonicalOrThrow('nfseDps.parseId', $value, self::SEPARATORS, self::PATTERN, 'nfseDps.R1', upper: true);
        $inscType = $s[10];
        $rawInsc = \substr($s, 11, 14);

        return new NfseDpsIdInfo(
            municipalityCode: \substr($s, 3, 7),
            inscType: $inscType,
            insc: $inscType === '1' ? \substr($rawInsc, 3) : $rawInsc,
            series: \substr($s, 25, 5),
            number: \substr($s, 30, 15),
        );
    }

    /**
     * Builds a 45-char NFS-e DPS identifier from its fields (nfseDps.R3).
     *
     * @throws BrasilInterfaceException invalid_input when any field is invalid (nfseDps.R3)
     */
    public static function buildId(
        string $municipalityCode,
        string $inscType,
        string $insc,
        string $series,
        string $number,
    ): string {
        $mun = Normalise::trimmed($municipalityCode);
        $tp = Normalise::trimmed($inscType);
        $doc = \strtoupper(Normalise::trimmed($insc)); // ASCII only since PHP 8.2
        $ser = Normalise::trimmed($series);
        $num = Normalise::trimmed($number);

        if (\preg_match('/\A[0-9]{7}\z/', $mun) !== 1) {
            throw self::buildError('invalid municipalityCode');
        }

        if ($tp === '1') {
            if (\preg_match('/\A[0-9]{11}\z/', $doc) !== 1) {
                throw self::buildError('invalid CPF insc');
            }
            $paddedInsc = '000' . $doc;
        } elseif ($tp === '2') {
            if (\preg_match('/\A[0-9A-Z]{14}\z/', $doc) !== 1) {
                throw self::buildError('invalid CNPJ insc');
            }
            $paddedInsc = $doc;
        } else {
            throw self::buildError('invalid inscType');
        }

        if (\preg_match('/\A[0-9]{1,5}\z/', $ser) !== 1 || \preg_match('/\A[0-9]{1,15}\z/', $num) !== 1) {
            throw self::buildError('invalid series or number');
        }

        return 'DPS' . $mun . $tp . $paddedInsc . \str_pad($ser, 5, '0', \STR_PAD_LEFT) . \str_pad($num, 15, '0', \STR_PAD_LEFT);
    }

    private static function buildError(string $detail): BrasilInterfaceException
    {
        return new BrasilInterfaceException(
            ErrorKind::InvalidInput,
            'nfseDps.buildId',
            "nfseDps.buildId: {$detail}",
            rule: 'nfseDps.R3',
        );
    }
}
