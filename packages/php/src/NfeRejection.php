<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Generated\NfeRejectionData;
use BrasilInterface\Internal\Normalise;

/**
 * NF-e/NFC-e SEFAZ status and rejection codes (cStat) from MOC 7.0 Anexo I §4.4. `get()` reads the 612 codes of the
 * table; `isValid()` is true when `get()` finds one.
 */
final class NfeRejection
{
    private const SEPARATORS = ' ';
    private const PATTERN = '/\A[0-9]{3}\z/';

    /**
     * Whether the value is one of the 612 codes of the table (nfeRejection.R2).
     */
    public static function isValid(string $value): bool
    {
        return self::get($value) !== null;
    }

    /** The record of a code of the table, or null when there is none (C-NULL-1). Never raises for its key. */
    public static function get(string $value): ?NfeRejectionInfo
    {
        $s = Normalise::canonical($value, self::SEPARATORS, self::PATTERN);
        if ($s === null) {
            return null;
        }
        foreach (NfeRejectionData::NFE_REJECTION as [$code, $category, $message, $fix]) {
            if ($code === $s) {
                return new NfeRejectionInfo($code, $category, $message, $fix);
            }
        }

        return null;
    }
}
