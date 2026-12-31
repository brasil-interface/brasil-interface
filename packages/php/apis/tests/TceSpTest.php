<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\Generated\Readers;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Reply;
use BrasilInterface\Apis\Internal\Respond;
use BrasilInterface\Apis\RevenueQuery;
use BrasilInterface\Apis\TceSp;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

final class TceSpTest extends TestCase
{
    /** @return iterable<string, array{RevenueQuery, string}> */
    public static function badQueries(): iterable
    {
        yield 'over cap' => [new RevenueQuery(\str_repeat('a', 257), 2024, 1), 'municipality'];
        yield 'path traversal' => [new RevenueQuery('../admin', 2024, 1), 'municipality'];
        yield 'year low' => [new RevenueQuery('alfa', 2013, 1), 'year'];
        yield 'year high' => [new RevenueQuery('alfa', 2101, 1), 'year'];
        yield 'month low' => [new RevenueQuery('alfa', 2024, 0), 'month'];
        yield 'month high' => [new RevenueQuery('alfa', 2024, 13), 'month'];
    }

    #[DataProvider('badQueries')]
    public function testBadQueryRefusedBeforeRequest(RevenueQuery $query, string $field): void
    {
        try {
            TceSp::listRevenues($query);
            self::fail('expected invalid_argument');
        } catch (BrasilInterfaceApiException $e) {
            self::assertSame([ApiErrorKind::InvalidArgument, $field, 'tceSp.R2'], [$e->kind, $e->field, $e->rule]);
        }
    }

    public function testNonObjectArrayItemsRaiseUpstream(): void
    {
        $prev = Http::$transport;
        Http::$transport = static fn(): Reply => new Reply(200, '[123]');
        try {
            foreach ([
                static fn() => TceSp::listMunicipalities(),
                static fn() => TceSp::listRevenues(new RevenueQuery('alfa', 2024, 1)),
            ] as $call) {
                try {
                    $call();
                    self::fail('expected upstream');
                } catch (BrasilInterfaceApiException $e) {
                    self::assertSame(ApiErrorKind::Upstream, $e->kind);
                }
            }
        } finally {
            Http::$transport = $prev;
        }
    }

    public function testRecordReadersAndNonObjectDispatch(): void
    {
        self::assertSame('ok', Readers::optionalField('tceSp.listRevenues', ['k' => 'ok'], 'k', 'tceSp.R2'));
        self::assertNull(Readers::optionalField('tceSp.listRevenues', [], 'k', 'tceSp.R2'));
        $reply = Respond::line('{"fn":"tceSp.listRevenues","args":["bad"]}');
        $error = $reply['error'] ?? null;
        self::assertIsArray($error);
        self::assertSame('query', $error['field'] ?? null);
        try {
            Readers::optionalField('tceSp.listRevenues', ['k' => 1], 'k', 'tceSp.R2');
            self::fail('expected invalid_argument');
        } catch (BrasilInterfaceApiException $e) {
            self::assertSame('k', $e->field);
        }
        try {
            Readers::requiredField('tceSp.listRevenues', ['k' => 1], 'k', 'tceSp.R2');
            self::fail('expected invalid_argument');
        } catch (BrasilInterfaceApiException $e) {
            self::assertSame('k', $e->field);
        }
        self::expectException(BrasilInterfaceApiException::class);
        Readers::requiredIntField('tceSp.listRevenues', ['year' => '2024'], 'year', 'tceSp.R2');
    }
}
