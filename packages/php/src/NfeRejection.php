<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Generated\NfeRejectionData;
use BrasilInterface\Internal\Normalise;

/**
 * NF-e/NFC-e SEFAZ status and rejection codes (cStat): 3 or 4 digits from MOC 7.0 Anexo I §4.4 and in-force NTs
 * through 2026-12-24 (including NT 2025.002 v1.62). `get()` reads the 1,113 codes of the bundled table; `isValid()`
 * is true when `get()` finds one.
 */
final class NfeRejection
{
    private const SEPARATORS = ' ';
    private const PATTERN = '/\A[0-9]{3,4}\z/';

    /**
     * Whether the value is one of the 1,113 codes of the bundled table (nfeRejection.R2). `false` can also mean a
     * newer SEFAZ code not yet in the bundled table.
     */
    public static function isValid(string $value): bool
    {
        return self::get($value) !== null;
    }

    /**
     * The record of a code of the bundled table, or null when there is none (C-NULL-1), including a newer SEFAZ code
     * not yet in the bundled table. Never raises for its key.
     */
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
