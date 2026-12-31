<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\Bndes;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\BndesDatasetSearchQuery;
use BrasilInterface\Apis\Generated\Registry;
use BrasilInterface\Apis\Internal\Client;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Reply;
use PHPUnit\Framework\TestCase;

final class BndesTest extends TestCase
{
    protected function tearDown(): void
    {
        Http::$transport = null;
    }

    public function testValidationErrors(): void
    {
        $bad = [
            [new BndesDatasetSearchQuery(''), 'query', 'bndes.R1'],
            [new BndesDatasetSearchQuery(\str_repeat('x', 257)), 'query', 'bndes.R1'],
            [new BndesDatasetSearchQuery('a', 0), 'page', 'bndes.R1'],
            [new BndesDatasetSearchQuery('a', 450359962737050), 'page', 'bndes.R1'],
            [new BndesDatasetSearchQuery("a\xff"), 'query', 'bndes.R1'],
        ];
        foreach ($bad as [$query, $field, $rule]) {
            try {
                Bndes::searchDatasets($query);
                self::fail('expected error');
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame(ApiErrorKind::InvalidArgument, $e->kind);
                self::assertSame($field, $e->field);
                self::assertSame($rule, $e->rule);
            }
        }

        try {
            Bndes::getDataset("bad\xff");
            self::fail('expected invalid_input');
        } catch (BrasilInterfaceApiException $e) {
            self::assertSame(ApiErrorKind::InvalidInput, $e->kind);
            self::assertSame('name', $e->field);
            self::assertSame('bndes.R2', $e->rule);
        }
    }

    public function testRegistryBadInputs(): void
    {
        $cases = [
            ['not-an-object', 'query', 'bndes.R1'],
            [(object) ['query' => 123], 'query', 'bndes.R1'],
            [(object) ['query' => 'a', 'page' => 'x'], 'page', 'bndes.R1'],
        ];
        foreach ($cases as [$arg, $field, $rule]) {
            try {
                Registry::call('bndes.searchDatasets', [$arg], []);
                self::fail('expected error');
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame(ApiErrorKind::InvalidArgument, $e->kind);
                self::assertSame($field, $e->field);
                self::assertSame($rule, $e->rule);
            }
        }
    }

    public function testMalformedSearchAndGetBodies(): void
    {
        $summary = [
            'id' => '1',
            'name' => 'n',
            'title' => 't',
            'notes' => null,
            'url' => '',
            'organization' => null,
            'metadata_modified' => null,
            'num_resources' => 0,
        ];
        $dataset = [
            'id' => '1',
            'name' => 'n',
            'title' => 't',
            'notes' => 'd',
            'url' => 'https://example.invalid/ds',
            'organization' => ['title' => 'BNDES'],
            'license_title' => 'ODbL',
            'metadata_modified' => '2026-01-01',
            'tags' => [['name' => 'a']],
            'resources' => [
                [
                    'id' => 'r1',
                    'name' => 'CSV',
                    'format' => 'CSV',
                    'url' => '',
                    'description' => null,
                    'size' => null,
                    'last_modified' => null,
                ],
            ],
        ];
        $badSearch = [
            '[]',
            \json_encode(['success' => true, 'result' => ['count' => 1, 'results' => 'nope']]),
            \json_encode(['success' => true, 'result' => ['count' => 1, 'results' => ['bad']]]),
            \json_encode(['success' => true, 'result' => ['results' => []]]),
            \json_encode(['success' => true, 'result' => ['count' => -1, 'results' => []]]),
            \json_encode(['success' => true, 'result' => ['count' => 1, 'results' => [array_diff_key($summary, ['notes' => true])]]]),
            \json_encode(['success' => true, 'result' => ['count' => 1, 'results' => [array_merge($summary, ['notes' => 123])]]]),
            \json_encode(['success' => true, 'result' => ['count' => 1, 'results' => [array_diff_key($summary, ['organization' => true])]]]),
            \json_encode(['success' => true, 'result' => ['count' => 1, 'results' => [array_merge($summary, ['organization' => ['title' => 1]])]]]),
        ];
        foreach ($badSearch as $body) {
            Http::$transport = static fn(string $url, Client $client): Reply => new Reply(200, (string) $body, null);
            try {
                Bndes::searchDatasets(new BndesDatasetSearchQuery('a'));
                self::fail('expected upstream error');
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame(ApiErrorKind::Upstream, $e->kind);
            }
        }

        $badDataset = [
            \json_encode(['success' => true, 'result' => array_merge($dataset, ['tags' => 'nope'])]),
            \json_encode(['success' => true, 'result' => array_merge($dataset, ['tags' => ['nope']])]),
            \json_encode(['success' => true, 'result' => array_merge($dataset, ['resources' => ['nope']])]),
            \json_encode(['success' => true, 'result' => array_merge($dataset, ['resources' => [array_diff_key($dataset['resources'][0], ['size' => true])]])]),
        ];
        foreach ($badDataset as $body) {
            Http::$transport = static fn(string $url, Client $client): Reply => new Reply(200, (string) $body, null);
            try {
                Bndes::getDataset('n');
                self::fail('expected upstream error');
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame(ApiErrorKind::Upstream, $e->kind);
            }
        }
    }
}
