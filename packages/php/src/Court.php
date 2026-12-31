<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Generated\CourtData;
use BrasilInterface\Internal\Normalise;

/** Courts by the J.TR code of the CNJ case number: 107 codes, with name and acronym (court.R1 to R7). */
final class Court
{
    private const SEPARATORS = '.- ';
    private const PATTERN = '/\A[0-9]{3}\z/';

    /** Whether the value is one of the 107 codes (court.R5). Never raises. */
    public static function isValid(string $value): bool
    {
        return self::get($value) !== null;
    }

    /** The court of a J.TR code, or null when it is not one of the 107 codes (court.R6, C-NULL-1). Never raises. */
    public static function get(string $value): ?CourtInfo
    {
        $code = Normalise::canonical($value, self::SEPARATORS, self::PATTERN);
        foreach (CourtData::COURT as $row) {
            if ($row[0] === $code) {
                return new CourtInfo(...$row);
            }
        }

        return null;
    }

    /**
     * The 107 courts and bodies, in ascending code order (court.R7).
     *
     * @return list<CourtInfo>
     */
    public static function list(): array
    {
        return array_map(static fn(array $row): CourtInfo => new CourtInfo(...$row), CourtData::COURT);
    }
}
