<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Text;

/**
 * TCE-SP Transparência API: municipalities and monthly revenues (tceSp.R1 to R8).
 *
 * Municipal expenses are excluded (PESSOA FÍSICA PII and size; DEC-680).
 * Revenue amounts stay verbatim in Brazilian format (e.g. `"3.792,38"`; DEC-681).
 */
final class TceSp
{
    private const BASE_URL = 'https://transparencia.tce.sp.gov.br';
    private const RULE_QUERY = 'tceSp.R2';
    private const MAX_CODE_POINTS = 256;
    private const SLUG_PATTERN = '/\A[a-z0-9]+(-[a-z0-9]+)*\z/';
    private const YEAR_MIN = 2014;
    private const YEAR_MAX = 2100;
    private const MONTH_MIN = 1;
    private const MONTH_MAX = 12;

    /**
     * Lists São Paulo municipalities audited by TCE-SP, sorted ascending by slug.
     *
     * @return list<TceSpMunicipality>
     * @throws BrasilInterfaceApiException
     */
    public static function listMunicipalities(?string $baseUrl = null, int|float $timeout = 10, ?string $userAgent = null): array
    {
        $fn = 'tceSp.listMunicipalities';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $body = Http::getJson($client, '/api/json/municipios');
        if (!\is_array($body) || !\array_is_list($body)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $rows = [];
        foreach ($body as $item) {
            if (!$item instanceof \stdClass) {
                throw Http::upstream($fn, 'the reply has an unknown shape');
            }
            $rows[] = new TceSpMunicipality(
                self::field($fn, $item, 'municipio'),
                self::field($fn, $item, 'municipio_extenso'),
            );
        }
        \usort($rows, static fn(TceSpMunicipality $a, TceSpMunicipality $b): int => \strcmp($a->slug, $b->slug));

        return $rows;
    }

    /**
     * Lists monthly revenues for a TCE-SP municipality in server order.
     *
     * `amount` stays verbatim in Brazilian format (e.g. `"3.792,38"`), without numeric conversion (DEC-681).
     *
     * @return list<Revenue>
     * @throws BrasilInterfaceApiException
     */
    public static function listRevenues(
        RevenueQuery $query,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): array {
        $fn = 'tceSp.listRevenues';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $slug = self::validateMunicipality($fn, $query->municipality);
        $year = self::validateRange($fn, $query->year, 'year', self::YEAR_MIN, self::YEAR_MAX);
        $month = self::validateRange($fn, $query->month, 'month', self::MONTH_MIN, self::MONTH_MAX);
        $body = Http::getJson($client, "/api/json/receitas/{$slug}/{$year}/{$month}");
        if (!\is_array($body) || !\array_is_list($body)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $rows = [];
        foreach ($body as $item) {
            if (!$item instanceof \stdClass) {
                throw Http::upstream($fn, 'the reply has an unknown shape');
            }
            $rows[] = new Revenue(
                agency: self::field($fn, $item, 'orgao'),
                month: self::field($fn, $item, 'mes'),
                source: self::field($fn, $item, 'ds_fonte_recurso'),
                application: self::field($fn, $item, 'ds_cd_aplicacao_fixo'),
                heading: self::field($fn, $item, 'ds_alinea'),
                subheading: self::field($fn, $item, 'ds_subalinea'),
                amount: self::field($fn, $item, 'vl_arrecadacao'),
            );
        }

        return $rows;
    }

    private static function validateMunicipality(string $fn, string $raw): string
    {
        if (\mb_strlen($raw, 'UTF-8') > self::MAX_CODE_POINTS) {
            throw BrasilInterfaceApiException::badArgument($fn, 'municipality', self::RULE_QUERY, 'municipality exceeds 256 code points');
        }
        $slug = \strtolower(Text::trimmed($raw));
        if (\preg_match(self::SLUG_PATTERN, $slug) !== 1) {
            throw BrasilInterfaceApiException::badArgument($fn, 'municipality', self::RULE_QUERY, 'municipality must match ^[a-z0-9]+(-[a-z0-9]+)*$');
        }

        return $slug;
    }

    private static function validateRange(string $fn, int $value, string $field, int $lo, int $hi): int
    {
        if ($value < $lo || $value > $hi) {
            throw BrasilInterfaceApiException::badArgument($fn, $field, self::RULE_QUERY, "{$field} must be between {$lo} and {$hi}");
        }

        return $value;
    }

    private static function field(string $fn, \stdClass $item, string $key): string
    {
        if (!\property_exists($item, $key)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $value = $item->{$key};
        if (!\is_string($value)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $value;
    }
}
