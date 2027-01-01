<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Internal;

/** Reads the Retry-After header of a reply (C-NET-3). */
final class RetryAfter
{
    /** The longest wait a Retry-After gives, in whole seconds (DEC-343). */
    private const MAX_WAIT = 2147483647;
    private const SECONDS = '/\A[0-9]+\z/';
    private const DAY = 'Mon|Tue|Wed|Thu|Fri|Sat|Sun';
    private const DAY_LONG = 'Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday';
    private const MONTH = 'Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec';
    /** hh:mm:ss. A leap second (60) is refused: it names no instant (DEC-344). */
    private const TIME = '(?<time>(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9])';
    /** The three forms of an HTTP date: `Sun, 06 Nov 1994`, `Sunday, 06-Nov-94` and `Sun Nov  6 1994`, each with GMT or without. */
    private const HTTP_DATES = [
        '/\A(?:' . self::DAY . '), (?<day>[0-9]{2}) (?<month>' . self::MONTH . ') (?<year>[0-9]{4}) ' . self::TIME . ' GMT\z/',
        '/\A(?:' . self::DAY_LONG . '), (?<day>[0-9]{2})-(?<month>' . self::MONTH . ')-(?<year>[0-9]{2}) ' . self::TIME . ' GMT\z/',
        '/\A(?:' . self::DAY . ') (?<month>' . self::MONTH . ') (?<day>[ 0-9][0-9]) ' . self::TIME . ' (?<year>[0-9]{4})\z/',
    ];

    /** Seconds a Retry-After header asks for, as seconds or as a date (C-NET-3); null for text in neither. A date in the past gives 0. */
    public static function secondsOf(?string $header, ?int $now = null): ?int
    {
        if ($header === null) {
            return null;
        }
        $text = \trim($header, " \t");
        if (\preg_match(self::SECONDS, $text) === 1) {
            // Leading zeros do not count. More digits than the cap holds, or a count above it, gives no value (DEC-343).
            $digits = \ltrim($text, '0');

            return \strlen($digits) <= 10 && (float) $digits <= self::MAX_WAIT ? (int) $digits : null;
        }
        $at = self::httpDate($text);
        if ($at === null) {
            return null;
        }
        $wait = \max(0.0, $at - ($now ?? \time()));

        return $wait > self::MAX_WAIT ? null : (int) $wait;
    }

    /**
     * The instant of an HTTP date in one of its three forms, read in UTC from its fields: no locale, no default time zone.
     * An impossible date (`Sun, 31 Feb 2027`) is null, not a rolled-over day.
     */
    private static function httpDate(string $text): ?float
    {
        foreach (self::HTTP_DATES as $form) {
            if (\preg_match($form, $text, $m) !== 1) {
                continue;
            }
            $year = (int) $m['year'];
            if (\strlen($m['year']) === 2) {
                $year = self::fullYear($year);
            }
            $month = (int) \array_search($m['month'], \explode('|', self::MONTH), true) + 1;
            $day = (int) $m['day'];
            if (!\checkdate($month, $day, $year)) {
                return null;
            }
            [$hour, $minute, $second] = \array_map('intval', \explode(':', $m['time']));

            // A float: seconds since 1970 do not fit a 32-bit int after 2038 or before 1901.
            return Isodate::ofDate($year, $month, $day) * 86400.0 + $hour * 3600 + $minute * 60 + $second;
        }

        return null;
    }

    /** A two-digit year is in this century, or in the last one when that would be over 50 years ahead (C-NET-3). */
    private static function fullYear(int $year): int
    {
        $now = (int) \gmdate('Y');
        $near = $now - $now % 100 + $year;

        return $near > $now + 50 ? $near - 100 : $near;
    }
}
