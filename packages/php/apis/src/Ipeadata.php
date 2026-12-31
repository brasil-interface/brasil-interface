<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Isodate;
use BrasilInterface\Apis\Internal\Item;
use BrasilInterface\Apis\Internal\Text;

/** IPEADATA OData v4 client: series metadata and observations (ipeadata.R1 to R8). */
final class Ipeadata
{
    private const BASE_URL = 'https://www.ipeadata.gov.br';
    private const API_PREFIX = '/api/odata4';
    private const INT32_MIN = -2147483648;
    private const INT32_MAX = 2147483647;
    private const MAX_EXP = 324;
    private const DECIMAL_TOKEN = '/\A(-?)([0-9]+)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?\z/';
    private const DATE_PREFIX = '/\A([0-9]{4}-[0-9]{2}-[0-9]{2})(?:\z|T)/';

    /**
     * Metadata of one IPEADATA series by code, or null when not found (ipeadata.R3, R5).
     *
     * @throws BrasilInterfaceApiException on invalid input, invalid options, or upstream errors
     */
    public static function getMetadata(
        string $seriesCode,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): ?SeriesMetadata {
        $fn = 'ipeadata.getMetadata';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $code = self::encodeLiteral(self::seriesCodeOf($fn, $seriesCode));
        $rows = self::fetchRows($fn, $client, self::API_PREFIX . "/Metadados('{$code}')");
        if ($rows === []) {
            return null;
        }
        if (\count($rows) !== 1) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return self::metadataOf($fn, $rows[0], $client->numberKey);
    }

    /**
     * Every observation of one IPEADATA series by code, in service order (ipeadata.R4, R5).
     *
     * @return list<SeriesValue>
     * @throws BrasilInterfaceApiException on invalid input, invalid options, or upstream errors
     */
    public static function getValues(
        string $seriesCode,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): array {
        $fn = 'ipeadata.getValues';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $code = self::encodeLiteral(self::seriesCodeOf($fn, $seriesCode));
        $rows = self::fetchRows($fn, $client, self::API_PREFIX . "/ValoresSerie(SERCODIGO='{$code}')");

        return \array_map(
            static fn(mixed $row): SeriesValue => self::valueOf($fn, $row, $client->numberKey),
            $rows,
        );
    }

    /** @return list<mixed> */
    private static function fetchRows(string $fn, \BrasilInterface\Apis\Internal\Client $client, string $path): array
    {
        $body = Http::getJson($client, $path, null, true, 'ipeadata.R6');
        $value = $body instanceof \stdClass ? ($body->value ?? null) : null;
        if (!\is_array($value)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return \array_values($value);
    }

    private static function seriesCodeOf(string $fn, string $value): string
    {
        if (!Text::withinCap($value)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'seriesCode', 'ipeadata.R1', 'seriesCode is over 256 code points');
        }
        if (!Text::wellFormed($value)) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: seriesCode is not valid text", rule: 'ipeadata.R1', field: 'seriesCode');
        }
        $text = Text::trimmed($value);
        if ($text === '') {
            throw BrasilInterfaceApiException::badArgument($fn, 'seriesCode', 'ipeadata.R1', 'seriesCode is empty');
        }

        return $text;
    }

    private static function encodeLiteral(string $text): string
    {
        return \rawurlencode(\str_replace("'", "''", $text));
    }

    private static function requireKey(string $fn, \stdClass $row, string $name): mixed
    {
        if (!\property_exists($row, $name)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $row->{$name};
    }

    private static function optBool(string $fn, \stdClass $row, string $name): ?bool
    {
        $value = self::requireKey($fn, $row, $name);
        if ($value === null) {
            return null;
        }
        if (!\is_bool($value)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $value;
    }

    private static function reqInt32(string $fn, Item $row, string $name): int
    {
        $text = $row->decimal($name);
        if (\preg_match('/\A-?[0-9]+\z/', $text) !== 1) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $n = (float) $text;
        if ($n < self::INT32_MIN || $n > self::INT32_MAX) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return (int) $text;
    }

    private static function isoDatePrefix(string $fn, Item $row, string $name): string
    {
        $raw = $row->text($name);
        if (\preg_match(self::DATE_PREFIX, $raw, $m) !== 1 || Isodate::parseDay($m[1]) === null) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $m[1];
    }

    private static function plainDecimal(string $fn, \stdClass $row, string $name, string $numberKey): ?string
    {
        $value = self::requireKey($fn, $row, $name);
        if ($value === null) {
            return null;
        }
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $fields = \get_object_vars($value);
        $token = $fields[$numberKey] ?? null;
        if (\count($fields) !== 1 || !\is_string($token) || \preg_match(self::DECIMAL_TOKEN, $token, $m) !== 1) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $sign = $m[1];
        $intPart = $m[2];
        $fracPart = $m[3] ?? '';
        $expStr = $m[4] ?? '';
        $exp = $expStr === '' ? 0 : (int) $expStr;
        // The cast turns an exponent of hundreds of digits into 0, so its length is checked too.
        if (\strlen(\ltrim($expStr, '+-0')) > \strlen((string) self::MAX_EXP) || \abs($exp) > self::MAX_EXP) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $digits = $intPart . $fracPart;
        $point = \strlen($intPart) + $exp;
        if ($point <= 0) {
            $out = '0.' . \str_repeat('0', -$point) . $digits;
        } elseif ($point >= \strlen($digits)) {
            $out = $digits . \str_repeat('0', $point - \strlen($digits));
        } else {
            $out = \substr($digits, 0, $point) . '.' . \substr($digits, $point);
        }
        if (\str_contains($out, '.')) {
            [$head, $tail] = \explode('.', $out, 2);
            $head = \ltrim($head, '0');
            if ($head === '') {
                $head = '0';
            }
            $tail = \rtrim($tail, '0');
            $out = $tail === '' ? $head : "{$head}.{$tail}";
        } else {
            $out = \ltrim($out, '0');
            if ($out === '') {
                $out = '0';
            }
        }

        return $out === '0' ? '0' : $sign . $out;
    }

    private static function metadataOf(string $fn, mixed $value, string $numberKey): SeriesMetadata
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $value, $numberKey);

        return new SeriesMetadata(
            code: $row->text('SERCODIGO'),
            name: $row->optText('SERNOME'),
            comment: $row->optText('SERCOMENTARIO'),
            updatedAt: $row->optText('SERATUALIZACAO'),
            base: $row->optText('BASNOME'),
            sourceAcronym: $row->optText('FNTSIGLA'),
            sourceName: $row->optText('FNTNOME'),
            sourceUrl: $row->optText('FNTURL'),
            frequency: $row->optText('PERNOME'),
            unit: $row->optText('UNINOME'),
            multiplier: $row->optText('MULNOME'),
            status: $row->optText('SERSTATUS'),
            themeCode: self::reqInt32($fn, $row, 'TEMCODIGO'),
            countryCode: $row->optText('PAICODIGO'),
            numeric: self::optBool($fn, $value, 'SERNUMERICA'),
        );
    }

    private static function valueOf(string $fn, mixed $value, string $numberKey): SeriesValue
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $value, $numberKey);

        return new SeriesValue(
            code: $row->text('SERCODIGO'),
            date: self::isoDatePrefix($fn, $row, 'VALDATA'),
            value: self::plainDecimal($fn, $value, 'VALVALOR', $numberKey),
            territoryLevel: $row->text('NIVNOME'),
            territoryCode: $row->text('TERCODIGO'),
        );
    }
}
