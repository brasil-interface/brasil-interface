<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Internal;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;

/** The HTTP client of every call: one request with send(), or a GET with the retries of C-NET-3. No redirects, and a timeout over the whole request. */
final class Http
{
    public const VERSION = '1.2.0';
    private const LONGEST_MS = 2147483647; // a longer timeout is clamped: the value must fit a C int
    /** Waits before the first and the second retry, in seconds (C-NET-3). */
    private const WAITS = [1, 2];
    private const RETRY_STATUS = [502, 503, 504];
    /** Printable ASCII and not only spaces: curl sends a line break as it is, which starts another header (C-NET-2). */
    private const USER_AGENT = '/\A *[!-~][ -~]*\z/';
    private const SECONDS = '/\A[0-9]+\z/';
    /** The body limit of a 2xx or 404 reply, after any gzip the HTTP library undoes (DEC-340). */
    private const MAX_BODY = 32 * self::MEBIBYTE;
    public const MEBIBYTE = 1048576;
    /** The longest wait a Retry-After gives, in whole seconds (DEC-343). */
    private const MAX_WAIT = 2147483647;
    /**
     * An absolute http or https URL: the scheme in ASCII letters of any case (DEC-349), a host that is a name (an underscore
     * allowed, DEC-350) or an IPv6 literal, a port, and a path with no query or fragment (C-NET-2).
     */
    private const BASE_URL = '/\A((?i:https?)):\/\/(\[[0-9A-Fa-f:.]+\]|[^\/?#:@%\[\]\\\\]+)(?::([1-9][0-9]{0,4}))?(\/[^?#]*)?\z/';
    /** A path segment that is a dot segment, `.`, `..` or their encoded forms (DEC-348). */
    private const DOT_SEGMENT = '/\A(?:\.|%2[eE]){1,2}\z/';
    /** The characters an HTTP library refuses, and a % not followed by two hex digits (DEC-348). */
    private const REFUSED = '/["<>\\\\^`{|}\[\]]|%(?![0-9A-Fa-f]{2})/';
    // A host has no brackets but an IPv6 literal, which keeps them. A host has no % (DEC-350).
    private const REFUSED_HOST = '/["<>\\\\^`{|}]/';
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

    /**
     * Test seam: answers a call without the network. Null in production.
     *
     * @var (\Closure(string, Client): Reply)|null
     */
    public static ?\Closure $transport = null;

    /**
     * The client of one call. A null base URL or User-Agent means the default. A timeout of 0 or less, or a base URL that is
     * not an absolute http or https URL with a host, is invalid_argument before any request (C-NET-2).
     */
    public static function client(
        string $fn,
        string $defaultUrl,
        ?string $baseUrl,
        int|float $timeout,
        ?string $userAgent,
    ): Client {
        // NAN passes `<= 0` and would reach curl as 0, which means no limit.
        if (\is_nan($timeout) || $timeout <= 0) {
            throw BrasilInterfaceApiException::badArgument($fn, 'timeout', 'C-NET-2', 'timeout must be above 0 seconds');
        }
        $url = $baseUrl ?? $defaultUrl;
        $url = \str_ends_with($url, '/') ? \substr($url, 0, -1) : $url;
        if (!self::isAbsoluteHttp($url)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'baseUrl', 'C-NET-2', 'baseUrl must be an absolute http or https URL');
        }

        $agent = $userAgent ?? 'brasil-interface/' . self::VERSION;
        if ($agent === '' || \preg_match(self::USER_AGENT, $agent) !== 1) {
            throw BrasilInterfaceApiException::badArgument($fn, 'userAgent', 'C-NET-2', 'userAgent must be printable ASCII');
        }

        return new Client(
            $fn,
            $url,
            (int) \min(\ceil($timeout * 1000), self::LONGEST_MS),
            $agent,
            // A reply cannot know this key, so a number is read as text only where this call wrapped it (brasilApi.R18).
            \bin2hex(\random_bytes(16)),
        );
    }

    /**
     * An absolute http or https URL with a host, printable ASCII, no backslash, user info, query or fragment, no dot segment in its
     * path, and a port of 1 to 65535 (C-NET-2, DEC-348, DEC-350).
     */
    private static function isAbsoluteHttp(string $url): bool
    {
        if (\preg_match('/\A[!-~]+\z/', $url) !== 1 || \str_contains($url, '\\') || \preg_match(self::BASE_URL, $url, $m) !== 1) {
            return false;
        }
        // A bracketed host is an IPv6 address, as PHP's parser reads it (DEC-350).
        if ($m[2][0] === '[' && \filter_var(\substr($m[2], 1, -1), \FILTER_VALIDATE_IP, \FILTER_FLAG_IPV6) === false) {
            return false;
        }
        foreach (\explode('/', $m[4] ?? '') as $segment) {
            if (\preg_match(self::DOT_SEGMENT, $segment) === 1) {
                return false;
            }
        }

        return ($m[3] ?? '') === '' || (int) $m[3] <= 65535;
    }

    /**
     * The base URL as the request sends it: the characters an HTTP library refuses are percent-encoded, so the service gets
     * the same target in every language (DEC-348). An IPv6 literal keeps its brackets. The URL is checked by client().
     */
    private static function wire(string $root): string
    {
        // client() has checked the URL, so the match holds; the defaults only keep the list complete.
        \preg_match(self::BASE_URL, $root, $m);
        [, $scheme, $host, $port, $path] = $m + ['', '', '', '', ''];
        $portPart = $port === '' ? '' : ':' . $port;

        return $scheme . '://' . self::encode($host, self::REFUSED_HOST) . $portPart . self::encode($path, self::REFUSED);
    }

    private static function encode(string $text, string $pattern): string
    {
        return (string) \preg_replace_callback($pattern, static fn(array $c): string => \sprintf('%%%02X', \ord($c[0][0])), $text);
    }

    /**
     * One POST JSON with no retry (C-NET-3). Gives a 2xx or a 404 reply, and raises for any other status.
     */
    public static function post(Client $client, string $path, string $body): Reply
    {
        $reply = self::send($client, $path, form: $body);
        if (($reply->status >= 200 && $reply->status < 300) || $reply->status === 404) {
            return $reply;
        }

        throw self::upstream($client->fn, "HTTP {$reply->status}");
    }

    /**
     * One GET with the C-NET-3 retries. Gives a 2xx or a 404 reply, and raises for any other status. A 400 raises
     * invalid_input when the call has a refusal (brasilApi.R2).
     */
    public static function get(Client $client, string $path, ?Refusal $refusal = null): Reply
    {
        $failure = self::attempt($client, $path, $refusal);
        for ($attempt = 0; !$failure instanceof Reply && isset(self::WAITS[$attempt]); $attempt++) {
            \sleep(self::WAITS[$attempt]);
            $failure = self::attempt($client, $path, $refusal);
        }
        if ($failure instanceof Reply) {
            return $failure;
        }

        throw $failure;
    }

    /**
     * The JSON of a 2xx reply: objects are stdClass, arrays are lists. A 404 raises not_found under $notFoundRule. With $keepNumbers each
     * number is read as its text (numbersAsText), and with $signed a whole -0 stays apart from 0 (decodeSigned).
     */
    public static function getJson(
        Client $client,
        string $path,
        ?Refusal $refusal = null,
        bool $keepNumbers = false,
        string $notFoundRule = 'C-ERR-2',
        bool $signed = false,
    ): mixed {
        $reply = self::get($client, $path, $refusal);
        if ($reply->status === 404) {
            throw new BrasilInterfaceApiException(ApiErrorKind::NotFound, $client->fn, "{$client->fn}: HTTP 404", rule: $notFoundRule);
        }

        if ($signed) {
            return self::decodeSigned($reply->body);
        }
        if (!$keepNumbers) {
            return self::decode($reply->body);
        }

        return self::decodeKeepingNumbers($client, $reply->body);
    }

    /** The JSON of a reply body, or null when it is not JSON or not readable: no reader accepts null (DEC-800, DEC-801). */
    public static function decode(string $body): mixed
    {
        return JsonLimits::readable($body) ? \json_decode($body) : null;
    }

    /** Decodes JSON keeping every number as its raw text (`numbersAsText`). */
    public static function decodeKeepingNumbers(Client $client, string $body): mixed
    {
        if (!JsonLimits::readable($body)) {
            return null;
        }
        $text = self::numbersAsText($body, $client->numberKey);
        if ($text === null) {
            throw self::upstream($client->fn, 'reply body could not be read');
        }

        return \json_decode($text);
    }

    /**
     * The body with each JSON number written as the text "<$key><its text>", so json_decode keeps the digits of 0.0000001
     * and of 1e-3 (brasilApi.R18). $key is random per call and never sent, so a text of the reply does not start with it.
     * One text costs far less memory than an object for each number. Null when PCRE fails.
     */
    public static function numbersAsText(string $body, string $key): ?string
    {
        return self::mapNumbers($body, static fn(string $number): string => '"' . $key . $number . '"');
    }

    /** The text of a number that `numbersAsText` wrote, or null for any other value, a text of the reply included. */
    public static function numberText(mixed $value, string $key): ?string
    {
        return \is_string($value) && \str_starts_with($value, $key) ? \substr($value, \strlen($key)) : null;
    }

    /**
     * Decodes JSON where a whole -0 is the float -0.0, so a reader of whole numbers refuses it (bndes.R4).
     * json_decode reads it as the int 0.
     */
    public static function decodeSigned(string $body): mixed
    {
        if (!JsonLimits::readable($body)) {
            return null;
        }
        $text = self::mapNumbers($body, static fn(string $number): string => $number === '-0' ? '-0.0' : $number);

        return \json_decode((string) $text); // a body PCRE cannot read gives null, which no reader accepts
    }

    /**
     * The body with $write applied to each JSON number outside a string. Null when PCRE fails.
     *
     * @param \Closure(string): string $write
     */
    private static function mapNumbers(string $body, \Closure $write): ?string
    {
        // A digit after the token means a bad number such as -01, and a colon means a number as a key: both stay as sent,
        // so json_decode refuses them. No match starts inside a run of digits: each would read the space after it again.
        // The unrolled pattern keeps the JIT stack flat on long strings. Escape-heavy bodies need more backtracking:
        // the limit is raised here only, and restored after. A host limit of -1 (none) or above that is kept.
        $limit = \ini_get('pcre.backtrack_limit');
        $raise = $limit !== false && (int) $limit >= 0 && (int) $limit < 100000000;
        if ($raise) {
            \ini_set('pcre.backtrack_limit', '100000000');
        }
        try {
            return \preg_replace_callback(
                '/"[^"\\\\]*+(?:\\\\.[^"\\\\]*+)*+"?|-?(?<![0-9])(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?(?![0-9]|[ \t\r\n]*+:)/',
                static fn(array $m): string => $m[0][0] === '"' ? $m[0] : $write($m[0]),
                $body,
            );
        } finally {
            if ($raise) {
                \ini_set('pcre.backtrack_limit', $limit);
            }
        }
    }

    /**
     * The record of a 2xx reply, or null for a 404 reply (C-NULL-1). Any other status raises (C-NET-3).
     *
     * @template T
     * @param \Closure(Item): T $read
     * @return T|null
     */
    public static function recordOr404(Client $client, string $path, \Closure $read, ?Refusal $refusal = null): mixed
    {
        $reply = self::get($client, $path, $refusal);

        return $reply->status === 404 ? null : $read(new Item($client->fn, self::decode($reply->body)));
    }

    /** An upstream error: a status with no kind of its own, or a body outside the shape the rules give. */
    public static function upstream(string $fn, string $message): BrasilInterfaceApiException
    {
        return new BrasilInterfaceApiException(ApiErrorKind::Upstream, $fn, "{$fn}: {$message}", rule: 'C-ERR-2');
    }

    /**
     * One try. Gives the reply for a 2xx or a 404, a failure to retry for a network error, a timeout, or a 502
     * to 504, and raises for anything else.
     *
     * @return Reply|BrasilInterfaceApiException
     */
    private static function attempt(Client $client, string $path, ?Refusal $refusal): Reply|BrasilInterfaceApiException
    {
        try {
            $reply = self::send($client, $path);
        } catch (BrasilInterfaceApiException $e) {
            if ($e->kind === ApiErrorKind::Network || $e->kind === ApiErrorKind::Timeout) {
                return $e;
            }

            throw $e;
        }
        if (($reply->status >= 200 && $reply->status < 300) || $reply->status === 404) {
            return $reply;
        }
        if ($reply->status === 400 && $refusal !== null) {
            throw new BrasilInterfaceApiException(
                ApiErrorKind::InvalidInput,
                $client->fn,
                "{$client->fn}: refused by the service",
                rule: $refusal->rule,
                field: $refusal->field,
            );
        }
        $failure = self::upstream($client->fn, "HTTP {$reply->status}");
        if (\in_array($reply->status, self::RETRY_STATUS, true)) {
            return $failure;
        }

        throw $failure;
    }

    /**
     * One request, with no retry: a POST when there is a form, else a GET. A 429 raises here; any other status comes back.
     *
     * @param array<string, string>|string $form a form, or a JSON text
     * @param ?string               $basic the user and the password of Basic authorization, with a `:` between them
     */
    public static function send(
        Client $client,
        string $path,
        int $maxBody = self::MAX_BODY,
        #[\SensitiveParameter]
        array|string $form = [],
        #[\SensitiveParameter]
        ?string $basic = null,
    ): Reply {
        $url = self::wire($client->baseUrl) . $path;
        $reply = self::$transport !== null
            ? (self::$transport)($url, $client)
            : self::curl($client, $url, $maxBody, $form, $basic);
        if ($reply->status === 429) {
            throw new BrasilInterfaceApiException(
                ApiErrorKind::RateLimited,
                $client->fn,
                "{$client->fn}: HTTP 429",
                rule: 'C-ERR-2',
                retryAfter: self::retryAfterOf($reply->retryAfter),
            );
        }

        return $reply;
    }

    /**
     * One request with curl. The timeout covers the whole transfer, body included (C-NET-2); redirects are not followed (C-NET-6).
     * Only a 2xx or 404 body is kept, up to the limit; any other body is read and dropped (DEC-340). A 2xx or 404 body that is
     * not UTF-8 is upstream (DEC-341).
     *
     * @param array<string, string>|string $form a form, or a JSON text
     */
    private static function curl(
        Client $client,
        string $url,
        int $maxBody,
        #[\SensitiveParameter]
        array|string $form,
        #[\SensitiveParameter]
        ?string $basic,
    ): Reply {
        /** @var list<string> $retryAfter */
        $retryAfter = [];
        $headersDone = false;
        $body = '';
        $tooBig = false;
        $curl = \curl_init($url);
        \curl_setopt_array($curl, self::limits($client) + [
            CURLOPT_FOLLOWLOCATION => false,
            CURLOPT_HTTPHEADER => [
                'accept: application/json',
                ...(\is_string($form) ? ['content-type: application/json'] : []),
                ...($basic === null ? [] : ['authorization: Basic ' . \base64_encode($basic)]),
            ],
            CURLOPT_USERAGENT => $client->userAgent,
            CURLOPT_HEADERFUNCTION => static function (\CurlHandle $handle, string $line) use (&$retryAfter, &$headersDone): int {
                if (\stripos($line, 'retry-after:') === 0) {
                    $retryAfter[] = \rtrim(\substr($line, 12), "\r\n");
                }
                if (\trim($line) !== '') {
                    return \strlen($line);
                }
                // The headers are in. A reply that is not read ends the transfer here, so its body costs nothing (DEC-340).
                $headersDone = true;
                $status = \curl_getinfo($handle, CURLINFO_RESPONSE_CODE);

                return $status >= 200 && !self::readsBody($status) ? 0 : \strlen($line);
            },
            CURLOPT_WRITEFUNCTION => static function (\CurlHandle $handle, string $chunk) use (&$body, &$tooBig, $maxBody): int {
                if (\strlen($body) + \strlen($chunk) > $maxBody) {
                    $tooBig = true;

                    return 0;
                }
                $body .= $chunk;

                return \strlen($chunk);
            },
        ] + ($form === [] ? [] : [CURLOPT_POSTFIELDS => \is_string($form) ? $form : \http_build_query($form, '', '&')]));
        $done = \curl_exec($curl);
        $status = \curl_getinfo($curl, CURLINFO_RESPONSE_CODE);
        // One Retry-After header is read; two or more give no wait (DEC-343).
        $retryAfterHeader = \count($retryAfter) === 1 ? $retryAfter[0] : null;
        if ($headersDone && $status >= 200 && !self::readsBody($status)) {
            return new Reply($status, '', $retryAfterHeader);
        }
        if ($tooBig) {
            throw self::upstream($client->fn, 'reply body is over ' . $maxBody / self::MEBIBYTE . ' MiB');
        }
        if ($done !== true) {
            $kind = \curl_errno($curl) === CURLE_OPERATION_TIMEDOUT ? ApiErrorKind::Timeout : ApiErrorKind::Network;
            throw new BrasilInterfaceApiException($kind, $client->fn, "{$client->fn}: {$kind->value}", rule: 'C-ERR-2');
        }
        if (self::readsBody($status) && \preg_match('//u', $body) !== 1) {
            throw self::upstream($client->fn, 'reply body is not UTF-8');
        }

        return new Reply($status, $body, $retryAfterHeader);
    }

    /**
     * The time limits of one request. curl has a limit of its own for the connection, TLS included: 300 s unless it is set. So it is
     * set to the timeout too (C-NET-2). The system can still give up on a connection first: Linux does after about 2 minutes.
     *
     * @return array<int, int>
     */
    public static function limits(Client $client): array
    {
        return [CURLOPT_TIMEOUT_MS => $client->timeoutMs, CURLOPT_CONNECTTIMEOUT_MS => $client->timeoutMs];
    }

    /** Whether the body of a reply with this status is read: a 2xx, and a 404 that can carry the reason (DEC-340). */
    private static function readsBody(int $status): bool
    {
        return ($status >= 200 && $status < 300) || $status === 404;
    }

    /** Seconds a Retry-After header asks for, as seconds or as a date (C-NET-3); null for text in neither. A date in the past gives 0. */
    public static function retryAfterOf(?string $header, ?int $now = null): ?int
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
