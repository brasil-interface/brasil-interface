<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Internal;

/** The checks of a JSON body before it is parsed: its nesting, its numbers and its escapes (DEC-800, DEC-801). */
final class JsonLimits
{
    private const MAX_DEPTH = 100;
    private const MAX_NUMBER = 10000;
    /** It looks only where a number starts, so that its time grows with the text alone. */
    private const LONG_NUMBER = '/(?<![-+.0-9eE])[-+.0-9eE]{10001}/';
    /** The escape of a surrogate, with its partner when it has one (group 1). */
    private const SURROGATE = '/\G\\\\u[dD](?:[89abAB]..(\\\\u[dD][c-fC-F]..)|[89a-fA-F])/';

    /** Whether a body may be parsed. It does not say that the body is JSON. */
    public static function readable(string $body): bool
    {
        $depth = 0;
        $at = 0;
        $end = \strlen($body);
        while ($at < $end) {
            $run = \strcspn($body, '"[]{}', $at);
            if ($run > self::MAX_NUMBER && \preg_match(self::LONG_NUMBER, \substr($body, $at, $run)) === 1) {
                return false;
            }
            $at += $run;
            $byte = \substr($body, $at++, 1);
            if ($byte === '"') {
                $at = self::stringEnd($body, $at);
            } elseif ($byte === '[' || $byte === '{') {
                $depth++;
            } else {
                $depth--;
            }
            if ($depth > self::MAX_DEPTH || $at === null) {
                return false;
            }
        }

        return true;
    }

    /** The place after the string whose text starts at $at, or null when the string has a surrogate alone (DEC-801). */
    private static function stringEnd(string $body, int $at): ?int
    {
        $end = \strlen($body);
        while ($at < $end) {
            $at += \strcspn($body, '"\\', $at);
            if (\substr($body, $at, 1) === '"') {
                return $at + 1;
            }
            if (\substr($body, $at + 1, 1) === 'u' && \preg_match(self::SURROGATE, $body, $escape, 0, $at) === 1) {
                if (!isset($escape[1])) {
                    return null;
                }
                $at += 10;
            }
            $at += 2;
        }

        return $end;
    }
}
