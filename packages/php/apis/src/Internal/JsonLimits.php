<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Internal;

/** The checks of a JSON body before it is parsed: its nesting, its numbers and its escapes (DEC-800, DEC-801). */
final class JsonLimits
{
    private const MAX_DEPTH = 100;
    /** It looks only where a number starts, so that its time grows with the body alone. */
    private const LONG_NUMBER = '/(?<![-+.0-9eE])[-+.0-9eE]{10001}/';
    /** The same outside a string: a string is matched first and skipped. */
    private const LONG_NUMBER_OUTSIDE = '/"[^"\\\\]*+(?:\\\\.[^"\\\\]*+)*+"?(*SKIP)(*F)|(?<![-+.0-9eE])[-+.0-9eE]{10001}/s';
    private const SURROGATE = '/\\\\u[dD][89a-fA-F]/';
    /** An escape that is not a surrogate pair is skipped, unless it is a surrogate alone. */
    private const LONE_SURROGATE = '/\\\\(?:u[dD][89abAB][0-9a-fA-F]{2}\\\\u[dD][c-fC-F][0-9a-fA-F]{2}|(?!u[dD][89a-fA-F]).)(*SKIP)(*F)|\\\\u[dD][89a-fA-F]/s';

    /** Whether a body may be parsed. It does not say that the body is JSON. A body PCRE cannot read may not. */
    public static function readable(string $body): bool
    {
        return !self::found(self::LONG_NUMBER, self::LONG_NUMBER_OUTSIDE, $body)
            && !self::found(self::SURROGATE, self::LONE_SURROGATE, $body)
            && self::shallow($body);
    }

    /** Whether the exact pattern matches. The quick one, which also matches where it does not count, runs first. */
    private static function found(string $quick, string $exact, string $body): bool
    {
        return \preg_match($quick, $body) !== 0 && \preg_match($exact, $body) !== 0;
    }

    /** Whether lists and objects nest at most 100 levels deep (DEC-800). */
    private static function shallow(string $body): bool
    {
        $depth = 0;
        $end = \strlen($body);
        for ($at = \strcspn($body, '"[]{}'); $at < $end; $at += \strcspn($body, '"[]{}', $at)) {
            $byte = $body[$at++];
            if ($byte === '"') {
                $at = self::stringEnd($body, $at);
            } elseif ($byte === ']' || $byte === '}') {
                $depth--;
            } elseif (++$depth > self::MAX_DEPTH) {
                return false;
            }
        }

        return true;
    }

    /** The place after the string whose text starts at $at, or the end of a body that never closes it. */
    private static function stringEnd(string $body, int $at): int
    {
        $end = \strlen($body);
        while ($at < $end) {
            $at += \strcspn($body, '"\\', $at);
            if ($at < $end && $body[$at] === '"') {
                return $at + 1;
            }
            $at += 2;
        }

        return $end;
    }
}
