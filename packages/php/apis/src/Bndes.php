<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Item;
use BrasilInterface\Apis\Internal\Text;

/** BNDES Dados Abertos CKAN v3 catalog client (bndes.R1 to R8). */
final class Bndes
{
    private const BASE_URL = 'https://dadosabertos.bndes.gov.br';
    private const PAGE_SIZE = 20;
    private const MAX_WHOLE = 9007199254740991;
    private const MAX_PAGE = 450359962737049;

    /**
     * Search public datasets in the BNDES CKAN v3 catalog (20 per page).
     *
     * @throws BrasilInterfaceApiException
     */
    public static function searchDatasets(
        BndesDatasetSearchQuery $query,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): BndesDatasetPage {
        $fn = 'bndes.searchDatasets';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $text = self::cleanText($fn, 'query', 'bndes.R1', $query->query, false);
        $page = $query->page ?? 1;
        if ($page < 1 || $page > self::MAX_PAGE) {
            throw BrasilInterfaceApiException::badArgument($fn, 'page', 'bndes.R1', 'page is out of range');
        }
        $start = ($page - 1) * self::PAGE_SIZE;
        $path = '/api/3/action/package_search?q=' . \rawurlencode($text) . '&rows=' . self::PAGE_SIZE . "&start={$start}";
        $body = Http::getJson($client, $path, signed: true);
        $result = self::envelope($fn, $body);
        $count = self::whole($fn, $result, 'count');
        $rows = $result->results ?? null;
        if (!\is_array($rows)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $items = \array_values(\array_map(
            static fn(mixed $row): BndesDatasetSummary => self::summaryOf($fn, $row, $client->numberKey),
            $rows,
        ));

        return new BndesDatasetPage($items, $start + \count($items) < $count);
    }

    /**
     * Fetch metadata and resources for a BNDES dataset by slug or UUID (null on HTTP 404).
     *
     * @throws BrasilInterfaceApiException
     */
    public static function getDataset(
        string $name,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): ?BndesDataset {
        $fn = 'bndes.getDataset';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $text = self::cleanText($fn, 'name', 'bndes.R2', $name, true);
        $reply = Http::get($client, '/api/3/action/package_show?id=' . \rawurlencode($text));
        if ($reply->status === 404) {
            return null;
        }
        $body = Http::decodeSigned($reply->body);
        $result = self::envelope($fn, $body);
        $rawTags = $result->tags ?? null;
        $rawResources = $result->resources ?? null;
        if (!\is_array($rawTags) || !\is_array($rawResources)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $tags = [];
        foreach ($rawTags as $t) {
            if (!$t instanceof \stdClass) {
                throw Http::upstream($fn, 'the reply has an unknown shape');
            }
            $tags[] = (new Item($fn, $t, $client->numberKey))->text('name');
        }
        $resources = \array_values(\array_map(
            static fn(mixed $r): BndesDatasetResource => self::resourceOf($fn, $r, $client->numberKey),
            $rawResources,
        ));
        $item = new Item($fn, $result, $client->numberKey);

        return new BndesDataset(
            id: $item->text('id'),
            name: $item->text('name'),
            title: $item->text('title'),
            notes: self::optStr($fn, $result, 'notes', false),
            link: self::optStr($fn, $result, 'url', true),
            organization: self::orgTitle($fn, $result),
            licenseTitle: self::optStr($fn, $result, 'license_title', false),
            modifiedAt: self::optStr($fn, $result, 'metadata_modified', false),
            tags: $tags,
            resources: $resources,
        );
    }

    private static function cleanText(string $fn, string $field, string $rule, string $value, bool $asInput): string
    {
        if (!Text::withinCap($value)) {
            throw BrasilInterfaceApiException::badArgument($fn, $field, $rule, "{$field} is over 256 code points");
        }
        if (!Text::wellFormed($value)) {
            if ($asInput) {
                throw new BrasilInterfaceApiException(
                    ApiErrorKind::InvalidInput,
                    $fn,
                    "{$fn}: {$field} is not valid text",
                    rule: $rule,
                    field: $field,
                );
            }
            throw BrasilInterfaceApiException::badArgument($fn, $field, $rule, "{$field} is not valid text");
        }
        $text = Text::trimmed($value);
        if ($text === '') {
            throw BrasilInterfaceApiException::badArgument($fn, $field, $rule, "{$field} is empty");
        }

        return $text;
    }

    private static function envelope(string $fn, mixed $body): \stdClass
    {
        if (!$body instanceof \stdClass || ($body->success ?? null) !== true || !($body->result ?? null) instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $body->result;
    }

    private static function optStr(string $fn, \stdClass $obj, string $key, bool $blankNone): ?string
    {
        if (!\property_exists($obj, $key)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $value = $obj->{$key};
        if ($value === null) {
            return null;
        }
        if (!\is_string($value)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return ($blankNone && $value === '') ? null : $value;
    }

    private static function whole(string $fn, \stdClass $obj, string $key): int
    {
        if (!\property_exists($obj, $key)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $value = $obj->{$key};
        if (!\is_int($value) || $value < 0 || $value > self::MAX_WHOLE) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $value;
    }

    private static function optWhole(string $fn, \stdClass $obj, string $key): ?int
    {
        if (!\property_exists($obj, $key)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $obj->{$key} === null ? null : self::whole($fn, $obj, $key);
    }

    private static function orgTitle(string $fn, \stdClass $obj): ?string
    {
        if (!\property_exists($obj, 'organization')) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $org = $obj->organization;
        if ($org === null) {
            return null;
        }
        if (!$org instanceof \stdClass || !\is_string($org->title ?? null)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $org->title;
    }

    private static function summaryOf(string $fn, mixed $raw, string $numberKey): BndesDatasetSummary
    {
        if (!$raw instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $item = new Item($fn, $raw, $numberKey);

        return new BndesDatasetSummary(
            id: $item->text('id'),
            name: $item->text('name'),
            title: $item->text('title'),
            notes: self::optStr($fn, $raw, 'notes', false),
            link: self::optStr($fn, $raw, 'url', true),
            organization: self::orgTitle($fn, $raw),
            modifiedAt: self::optStr($fn, $raw, 'metadata_modified', false),
            resourceCount: self::whole($fn, $raw, 'num_resources'),
        );
    }

    private static function resourceOf(string $fn, mixed $raw, string $numberKey): BndesDatasetResource
    {
        if (!$raw instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $item = new Item($fn, $raw, $numberKey);

        return new BndesDatasetResource(
            id: $item->text('id'),
            name: $item->text('name'),
            format: $item->text('format'),
            resourceLink: self::optStr($fn, $raw, 'url', true),
            description: self::optStr($fn, $raw, 'description', false),
            size: self::optWhole($fn, $raw, 'size'),
            lastModified: self::optStr($fn, $raw, 'last_modified', false),
        );
    }
}
