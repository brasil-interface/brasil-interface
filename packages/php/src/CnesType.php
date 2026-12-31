<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Generated\CnesTypeData;
use BrasilInterface\Internal\Normalise;

/**
 * CNES health facility types: the 39 codes from the Ministério da Saúde Open Data API (cnesType.R1 to R4).
 * Inputs accept 1 or 2 ASCII digits and left-zero-pad 1-digit values to 2 digits (DEC-750).
 */
final class CnesType
{
    private const PATTERN = '/\A[0-9]{1,2}\z/';

    /** Whether the value is one of the 39 CNES facility type codes (cnesType.R1, R2). */
    public static function isValid(string $value): bool
    {
        return self::get($value) !== null;
    }

    /** The record of a CNES facility type code, or null when invalid or absent (cnesType.R1 to R3, C-NULL-1). */
    public static function get(string $value): ?CnesTypeInfo
    {
        $trimmed = Normalise::bounded($value);
        if ($trimmed === null || \preg_match(self::PATTERN, $trimmed) !== 1) {
            return null;
        }
        $s = \str_pad($trimmed, 2, '0', \STR_PAD_LEFT);
        foreach (CnesTypeData::CNES_TYPE as [$code, $description]) {
            if ($code === $s) {
                return new CnesTypeInfo($code, $description);
            }
        }

        return null;
    }

    /**
     * All 39 CNES facility types in ascending code order (cnesType.R4).
     *
     * @return list<CnesTypeInfo>
     */
    public static function list(): array
    {
        return \array_map(
            static fn(array $row): CnesTypeInfo => new CnesTypeInfo($row[0], $row[1]),
            CnesTypeData::CNES_TYPE,
        );
    }
}
