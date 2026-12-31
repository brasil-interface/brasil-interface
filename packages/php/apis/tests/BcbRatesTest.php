<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BcbRates;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\DailyRatesQuery;
use BrasilInterface\Apis\Generated\BcbRatesRegistry;
use BrasilInterface\Apis\HomeLoanRatesQuery;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Reply;
use PHPUnit\Framework\TestCase;

final class BcbRatesTest extends TestCase
{
    private const HOME_ROW = '{"Mes":"Out-2026","Modalidade":"Financiamento imobiliário - Prefixado","Posicao":1,"InstituicaoFinanceira":"BANCO EXEMPLO S.A.","TaxaJurosAoMes":0.95,"TaxaJurosAoAno":12.00,"cnpj8":"00000001","anoMes":"2026-10"}';
    private const DAILY_ROW = '{"InicioPeriodo":"2026-12-01","FimPeriodo":"2026-12-07","codigoSegmento":null,"Segmento":"PESSOA FÍSICA","codigoModalidade":null,"Modalidade":"Cheque especial - Prefixado","Posicao":1,"InstituicaoFinanceira":"BANCO EXEMPLO S.A.","TaxaJurosAoMes":2.5,"TaxaJurosAoAno":34.49,"cnpj8":"00000001"}';

    protected function tearDown(): void
    {
        Http::$transport = null;
    }

    public function testValidation(): void
    {
        $homeCases = [
            [new HomeLoanRatesQuery('2026-13'), ApiErrorKind::InvalidArgument, 'yearMonth'],
            [new HomeLoanRatesQuery('   '), ApiErrorKind::InvalidArgument, 'yearMonth'],
            [new HomeLoanRatesQuery("\x80bad"), ApiErrorKind::InvalidInput, 'yearMonth'],
            [new HomeLoanRatesQuery(\str_repeat('x', 257)), ApiErrorKind::InvalidArgument, 'yearMonth'],
            [new HomeLoanRatesQuery('2026-10', '   '), ApiErrorKind::InvalidArgument, 'modality'],
            [new HomeLoanRatesQuery('2026-10', page: 0), ApiErrorKind::InvalidArgument, 'page'],
            [new HomeLoanRatesQuery('2026-10', page: 10_000_001), ApiErrorKind::InvalidArgument, 'page'],
        ];
        foreach ($homeCases as [$query, $kind, $field]) {
            $this->expectError(static fn() => BcbRates::listHomeLoanRates($query), $kind, $field);
        }

        $dailyCases = [
            [new DailyRatesQuery('not-date'), ApiErrorKind::InvalidArgument, 'startDate'],
            [new DailyRatesQuery('2026-02-30'), ApiErrorKind::InvalidArgument, 'startDate'],
            [new DailyRatesQuery('2026-12-01', '   '), ApiErrorKind::InvalidArgument, 'segment'],
            [new DailyRatesQuery('2026-12-01', modality: '   '), ApiErrorKind::InvalidArgument, 'modality'],
            [new DailyRatesQuery('2026-12-01', page: 0), ApiErrorKind::InvalidArgument, 'page'],
        ];
        foreach ($dailyCases as [$query, $kind, $field]) {
            $this->expectError(static fn() => BcbRates::listDailyRates($query), $kind, $field);
        }
    }

    public function testBadBodiesAndRowsAreUpstream(): void
    {
        foreach (['[]', '{"value":{}}', '{"value":["nope"]}', '{"value":[' . \str_replace('"Posicao":1', '"Posicao":-1', self::HOME_ROW) . ']}'] as $body) {
            Http::$transport = static fn(): Reply => new Reply(200, $body, null);
            $this->expectError(static fn() => BcbRates::listHomeLoanRates(new HomeLoanRatesQuery('2026-10'), baseUrl: 'https://olinda.example'), ApiErrorKind::Upstream, null);
        }
        Http::$transport = static fn(): Reply => new Reply(200, '{"value":["nope"]}', null);
        $this->expectError(static fn() => BcbRates::listDailyRates(new DailyRatesQuery('2026-12-01'), baseUrl: 'https://olinda.example'), ApiErrorKind::Upstream, null);
        $this->expectError(static fn() => BcbRates::listDailyPeriods(baseUrl: 'https://olinda.example'), ApiErrorKind::Upstream, null);
    }

    public function testListsHomeLoanDailyAndPeriods(): void
    {
        $home101 = \implode(',', \array_fill(0, 101, self::HOME_ROW));
        Http::$transport = static fn(): Reply => new Reply(200, '{"value":[' . $home101 . ']}', null);
        $page = BcbRates::listHomeLoanRates(new HomeLoanRatesQuery('2026-10', "Banco's Test", 2), baseUrl: 'https://olinda.example');
        self::assertTrue($page->hasMore);
        self::assertCount(100, $page->items);

        $daily101 = \implode(',', \array_fill(0, 101, self::DAILY_ROW));
        Http::$transport = static fn(): Reply => new Reply(200, '{"value":[' . $daily101 . ']}', null);
        $dPage = BcbRates::listDailyRates(new DailyRatesQuery('2026-12-01', 'PESSOA FÍSICA', 'Cheque especial - Prefixado', 1), baseUrl: 'https://olinda.example');
        self::assertTrue($dPage->hasMore);
        self::assertCount(100, $dPage->items);
        self::assertSame('PESSOA FÍSICA', $dPage->items[0]->segment);

        Http::$transport = static fn(): Reply => new Reply(200, '{"value":[{"inicioPeriodo":"2026-12-08","fimPeriodo":"2026-12-14"}]}', null);
        $periods = BcbRates::listDailyPeriods(baseUrl: 'https://olinda.example');
        self::assertCount(1, $periods);
        self::assertSame('2026-12-08', $periods[0]->startDate);
    }

    public function testRegistryRejectsNonObjectQuery(): void
    {
        $calls = BcbRatesRegistry::calls();
        $this->expectError(static fn() => $calls['bcbRates.listHomeLoanRates'](['nope'], []), ApiErrorKind::InvalidArgument, 'query');
        $this->expectError(static fn() => $calls['bcbRates.listDailyRates'](['nope'], []), ApiErrorKind::InvalidArgument, 'query');
    }

    /** @param \Closure(): mixed $call */
    private function expectError(\Closure $call, ApiErrorKind $kind, ?string $field): void
    {
        try {
            $call();
            self::fail('expected exception');
        } catch (BrasilInterfaceApiException $e) {
            self::assertSame($kind, $e->kind);
            if ($field !== null) {
                self::assertSame($field, $e->field);
            }
        }
    }
}
