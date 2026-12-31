<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\Aneel;
use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\AneelDatasetSearchQuery;
use BrasilInterface\Apis\Generated\AneelRegistry;
use BrasilInterface\Apis\Generated\Readers;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Reply;
use PHPUnit\Framework\TestCase;

final class AneelTest extends TestCase
{
    protected function tearDown(): void
    {
        Http::$transport = null;
    }

    public function testValidatesInputsBeforeNetwork(): void
    {
        $this->expectKind(ApiErrorKind::InvalidArgument, static fn() => Aneel::listTariffFlags(0));
        $this->expectKind(ApiErrorKind::InvalidArgument, static fn() => Aneel::listTariffFlags(1_000_001));
        $this->expectKind(ApiErrorKind::InvalidInput, static fn() => Aneel::searchDatasets(new AneelDatasetSearchQuery("\xED\xA0\x80")));
        $this->expectKind(ApiErrorKind::InvalidArgument, static fn() => Aneel::searchDatasets(new AneelDatasetSearchQuery('   ')));
        $this->expectKind(ApiErrorKind::InvalidArgument, static fn() => Aneel::searchDatasets(new AneelDatasetSearchQuery(\str_repeat('a', 257))));
        $this->expectKind(ApiErrorKind::InvalidArgument, static fn() => Aneel::searchDatasets(new AneelDatasetSearchQuery('energia', 0)));
        $this->expectKind(ApiErrorKind::InvalidArgument, static fn() => Readers::requiredField('fn', ['query' => 123], 'query', 'aneel.R4'));
        $this->expectKind(ApiErrorKind::InvalidArgument, static fn() => Readers::optionalIntField('fn', ['page' => 'bad'], 'page', 'C-OPT-2'));
        $this->expectKind(ApiErrorKind::InvalidArgument, static fn() => (AneelRegistry::calls()['aneel.searchDatasets'])(['bad'], []));
    }

    public function testRejectsBadEnvelopesAndRows(): void
    {
        $badFlags = [
            '{"success":true}',
            '{"success":true,"result":{"total":"bad","records":[]}}',
            '{"success":true,"result":{"total":0,"records":"bad"}}',
            '{"success":true,"result":{"total":-1,"records":[]}}',
            '{"success":true,"result":{"total":1,"records":["bad"]}}',
        ];
        foreach ($badFlags as $body) {
            Http::$transport = static fn(): Reply => new Reply(200, $body, null);
            $this->expectKind(ApiErrorKind::Upstream, static fn() => Aneel::listTariffFlags(1));
        }
        $badDatasets = [
            '{"success":true,"result":{"count":0,"results":"bad"}}',
            '{"success":true,"result":{"count":1,"results":["bad"]}}',
            '{"success":true,"result":{"count":1,"results":[{"id":"1","name":"a","title":"b","notes":5,"organization":null,"num_resources":0,"metadata_modified":null,"license_title":null}]}}',
            '{"success":true,"result":{"count":1,"results":[{"id":"1","name":"a","title":"b","notes":null,"organization":"bad","num_resources":0,"metadata_modified":null,"license_title":null}]}}',
            '{"success":true,"result":{"count":1,"results":[{"id":"1","name":"a","title":"b","organization":null,"num_resources":0,"metadata_modified":null,"license_title":null}]}}',
        ];
        foreach ($badDatasets as $body) {
            Http::$transport = static fn(): Reply => new Reply(200, $body, null);
            $this->expectKind(ApiErrorKind::Upstream, static fn() => Aneel::searchDatasets(new AneelDatasetSearchQuery('energia')));
        }
    }

    private function expectKind(ApiErrorKind $kind, callable $call): void
    {
        try {
            $call();
            self::fail("Expected {$kind->value}");
        } catch (BrasilInterfaceApiException $error) {
            self::assertSame($kind, $error->kind);
        }
    }
}
