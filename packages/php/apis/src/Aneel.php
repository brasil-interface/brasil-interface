<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Isodate;
use BrasilInterface\Apis\Internal\Item;
use BrasilInterface\Apis\Internal\Text;

/** ANEEL Dados Abertos CKAN v3 client (aneel.R1 to R9). */
final class Aneel
{
    private const BASE_URL = 'https://dadosabertos.aneel.gov.br';
    private const RESOURCE_ID = '0591b8f6-fe54-437b-b72b-1aa2efd46e42';
    private const FLAG_PAGE_SIZE = 50;
    private const DATASET_PAGE_SIZE = 20;
    private const MAX_PAGE = 1_000_000;
    private const WHOLE_MAX = 9_007_199_254_740_991.0;

    /**
     * Lists one page of ANEEL activated electricity tariff flags (50 per page).
     *
     * @throws BrasilInterfaceApiException
     */
    public static function listTariffFlags(
        mixed $page,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): TariffFlagPage {
        $fn = 'aneel.listTariffFlags';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $validPage = self::checkPage($fn, $page);
        $offset = ($validPage - 1) * self::FLAG_PAGE_SIZE;
        $path = '/api/3/action/datastore_search?resource_id=' . self::RESOURCE_ID
            . '&limit=' . self::FLAG_PAGE_SIZE . "&offset={$offset}";
        $body = Http::getJson($client, $path, null, true, 'aneel.R7');
        $result = self::envelopeOf($fn, $body);
        $total = self::wholeOf($fn, new Item($fn, $result, $client->numberKey), 'total');
        $records = $result->records ?? null;
        if (!\is_array($records)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $items = \array_values(\array_map(static fn(mixed $r): TariffFlag => self::flagOf($fn, $r, $client->numberKey), $records));

        return new TariffFlagPage($items, $offset + \count($items) < $total);
    }

    /**
     * Searches public ANEEL datasets by text (20 results per page).
     *
     * @throws BrasilInterfaceApiException
     */
    public static function searchDatasets(
        AneelDatasetSearchQuery $query,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): AneelDatasetPage {
        $fn = 'aneel.searchDatasets';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $text = self::queryTextOf($fn, $query->query);
        $page = $query->page ?? 1;
        $validPage = self::checkPage($fn, $page);
        $start = ($validPage - 1) * self::DATASET_PAGE_SIZE;
        $path = '/api/3/action/package_search?q=' . \rawurlencode($text)
            . '&rows=' . self::DATASET_PAGE_SIZE . "&start={$start}";
        $body = Http::getJson($client, $path, null, true, 'aneel.R7');
        $result = self::envelopeOf($fn, $body);
        $count = self::wholeOf($fn, new Item($fn, $result, $client->numberKey), 'count');
        $results = $result->results ?? null;
        if (!\is_array($results)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $items = \array_values(\array_map(static fn(mixed $r): AneelDatasetSummary => self::datasetOf($fn, $r, $client->numberKey), $results));

        return new AneelDatasetPage($items, $start + \count($items) < $count);
    }

    private static function checkPage(string $fn, mixed $page): int
    {
        if (!\is_int($page) || $page < 1 || $page > self::MAX_PAGE) {
            throw BrasilInterfaceApiException::badArgument($fn, 'page', 'aneel.R1', 'page must be an integer from 1 to 1000000');
        }

        return $page;
    }

    private static function queryTextOf(string $fn, string $value): string
    {
        if (!Text::withinCap($value)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'query', 'aneel.R4', 'query is over 256 code points');
        }
        if (!Text::wellFormed($value)) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: query is not valid text", rule: 'aneel.R4', field: 'query');
        }
        $text = Text::trimmed($value);
        if ($text === '') {
            throw BrasilInterfaceApiException::badArgument($fn, 'query', 'aneel.R4', 'query is empty');
        }

        return $text;
    }

    private static function envelopeOf(string $fn, mixed $body): \stdClass
    {
        if (!$body instanceof \stdClass || !\property_exists($body, 'success') || $body->success !== true) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        if (!\property_exists($body, 'result') || !$body->result instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $body->result;
    }

    /** A whole number from 0 to 2^53 - 1, from its decimal text, so 144.0 is 144 (aneel.R3, aneel.R6). */
    private static function wholeOf(string $fn, Item $row, string $name): int
    {
        $text = $row->decimal($name);
        if (!\ctype_digit($text) || (float) $text > self::WHOLE_MAX) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return (int) $text;
    }

    private static function optText(string $fn, \stdClass $obj, string $key): ?string
    {
        if (!\property_exists($obj, $key)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $value = $obj->{$key};
        if ($value !== null && !\is_string($value)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $value;
    }

    private static function isoDate(string $fn, Item $row, string $key): string
    {
        $text = $row->text($key);
        if (Isodate::parseDay($text) === null) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $text;
    }

    private static function flagOf(string $fn, mixed $raw, string $numberKey): TariffFlag
    {
        if (!$raw instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $raw, $numberKey);

        return new TariffFlag(
            id: self::wholeOf($fn, $row, '_id'),
            generatedDate: self::isoDate($fn, $row, 'DatGeracaoConjuntoDados'),
            competenceDate: self::isoDate($fn, $row, 'DatCompetencia'),
            flagName: $row->text('NomBandeiraAcionada'),
            additionalValue: $row->text('VlrAdicionalBandeira'),
        );
    }

    private static function orgTitle(string $fn, \stdClass $raw): ?string
    {
        if (!\property_exists($raw, 'organization')) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $org = $raw->organization;
        if ($org === null) {
            return null;
        }
        if (!$org instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return self::optText($fn, $org, 'title');
    }

    private static function datasetOf(string $fn, mixed $raw, string $numberKey): AneelDatasetSummary
    {
        if (!$raw instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $raw, $numberKey);

        return new AneelDatasetSummary(
            id: $row->text('id'),
            name: $row->text('name'),
            title: $row->text('title'),
            notes: self::optText($fn, $raw, 'notes'),
            organization: self::orgTitle($fn, $raw),
            resourceCount: self::wholeOf($fn, $row, 'num_resources'),
            modifiedAt: self::optText($fn, $raw, 'metadata_modified'),
            licenseTitle: self::optText($fn, $raw, 'license_title'),
        );
    }
}
