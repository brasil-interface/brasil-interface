<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Generated\FreightData;
use BrasilInterface\Internal\Isodate;

/**
 * The minimum price of a full-load truck trip, by the ANTT tables (freight.R1 to freight.R7).
 *
 * The sum is exact in a 64-bit integer: with 6-digit distances it stays below 10^17, and nothing is a float.
 */
final class Freight
{
    private const FN = 'freight.calculate';
    private const DISTANCE = '/\A(?<whole>[0-9]{1,6})(?:\.(?<places>[0-9]{1,3}))?\z/';
    /** One cent, in the unit of the exact sum: 0.001 km x R$ 0.0001 x 0.01. */
    private const CENT = 10 ** 7;

    /**
     * The minimum price of a full-load truck trip, by the ANTT table in force on the day (freight.R3, freight.R6).
     * The toll is not part of it and is paid on top.
     *
     * @throws BrasilInterfaceException invalid_input for a bad `date`, out_of_range for a day with no official table in this version,
     *                                  invalid_argument for any other bad field
     */
    public static function calculate(FreightInput $fields): FreightResult
    {
        if (Isodate::parseDay($fields->date) === null) {
            throw new BrasilInterfaceException(ErrorKind::InvalidInput, self::FN, self::FN . ': date is not a real YYYY-MM-DD day', rule: 'freight.R1');
        }
        $loaded = self::metres($fields->distanceKm);
        if ($loaded === null || $loaded === 0) {
            throw BrasilInterfaceException::badArgument(self::FN, 'distanceKm', 'freight.R2', 'distanceKm must be above zero, like 123.4');
        }
        $empty = self::metres($fields->emptyReturnKm ?? '0');
        if ($empty === null) {
            throw BrasilInterfaceException::badArgument(self::FN, 'emptyReturnKm', 'freight.R2', 'emptyReturnKm must be like 123.4');
        }
        [$validFrom, $validUntil, $act, , , $column, $ccd, $cc] = self::row($fields);
        $perKm = (int) \str_replace('.', '', $ccd);
        $sum = ($loaded * 100 + $empty * 92) * $perKm + (int) \str_replace('.', '', $cc) * self::CENT;
        $cents = (string) \intdiv($sum + \intdiv(self::CENT, 2), self::CENT);
        $floor = \substr($cents, 0, -2) . '.' . \substr($cents, -2);

        return new FreightResult($floor, $ccd, $cc, (int) $column, $act, $validFrom, $validUntil);
    }

    /** A distance in metres (freight.R2), or null when it is not one. */
    private static function metres(string $value): ?int
    {
        if (\preg_match(self::DISTANCE, $value, $m) !== 1) {
            return null;
        }

        return (int) ($m['whole'] . \str_pad($m['places'] ?? '', 3, '0'));
    }

    /**
     * The coefficients in force on the day for the vehicle and the cargo (freight.R3 to freight.R5).
     *
     * @return non-empty-list<string> a row of FreightData::FREIGHT
     */
    private static function row(FreightInput $fields): array
    {
        $date = $fields->date;
        $inForce = \array_filter(FreightData::FREIGHT, static fn(array $r): bool => \strcmp($r[0], $date) <= 0 && \strcmp($date, $r[1]) <= 0);
        if ($inForce === []) {
            throw new BrasilInterfaceException(ErrorKind::OutOfRange, self::FN, self::FN . ': no official table for this date in this version', rule: 'freight.R3');
        }
        if ($fields->axles < 2) {
            throw BrasilInterfaceException::badArgument(self::FN, 'axles', 'freight.R4', 'axles must be a whole number, 2 or more');
        }
        $ofTable = \array_filter($inForce, static fn(array $r): bool => $r[3] === $fields->table);
        if ($ofTable === []) {
            throw BrasilInterfaceException::badArgument(self::FN, 'table', 'freight.R5', 'table must be A, B, C or D');
        }
        $ofCargo = \array_filter($ofTable, static fn(array $r): bool => $r[4] === $fields->cargo);
        if ($ofCargo === []) {
            throw BrasilInterfaceException::badArgument(self::FN, 'cargo', 'freight.R5', 'unknown cargo type');
        }

        // From fewer to more axles: the last column up to the count asked, or else the first one (R4).
        return \array_find(\array_reverse($ofCargo), static fn(array $r): bool => (int) $r[5] <= $fields->axles) ?? $ofCargo[\array_key_first($ofCargo)];
    }
}
