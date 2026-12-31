<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\Generated\PncpRegistry;
use BrasilInterface\Apis\Generated\Readers;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Reply;
use BrasilInterface\Apis\Pncp;
use BrasilInterface\Apis\TenderQuery;
use PHPUnit\Framework\TestCase;

final class PncpTest extends TestCase
{
    private const SAMPLE_TENDER = '{"numeroControlePNCP":"1","numeroCompra":"PE1","anoCompra":2026,'
        . '"processo":"P1","orgaoEntidade":{"cnpj":"11222333000181","razaoSocial":"ORG"},'
        . '"unidadeOrgao":{"nomeUnidade":"U","municipioNome":"M","ufSigla":"SP"},'
        . '"modalidadeId":6,"modalidadeNome":"Pregao","situacaoCompraNome":"OK",'
        . '"objetoCompra":"Obj","valorTotalEstimado":10.5,"dataPublicacaoPncp":"2026-12-01T00:00:00"}';

    protected function tearDown(): void
    {
        Http::$transport = null;
    }

    public function testListTendersValidation(): void
    {
        $bad = [
            [new TenderQuery('bad', '2026-12-02', 6), ApiErrorKind::InvalidInput],
            [new TenderQuery('2026-02-30', '2026-03-01', 6), ApiErrorKind::InvalidInput],
            [new TenderQuery('2026-12-05', '2026-12-01', 6), ApiErrorKind::InvalidArgument],
            [new TenderQuery('2026-12-01', '2026-12-02', 0), ApiErrorKind::InvalidArgument],
            [new TenderQuery('2026-12-01', '2026-12-02', 10000), ApiErrorKind::InvalidArgument],
            [new TenderQuery('2026-12-01', '2026-12-02', 6, 0), ApiErrorKind::InvalidArgument],
            [new TenderQuery('2026-12-01', '2026-12-02', 6, 9007199254740992), ApiErrorKind::InvalidArgument],
        ];
        foreach ($bad as [$query, $kind]) {
            try {
                Pncp::listTenders($query);
                self::fail('expected exception');
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame($kind, $e->kind);
            }
        }
    }

    public function testListTendersUpstreamErrors(): void
    {
        $query = new TenderQuery('2026-12-01', '2026-12-02', 6);
        $badBodies = [
            'not-json',
            '{"data":["bad"],"paginasRestantes":0}',
            '{"data":[' . self::SAMPLE_TENDER . ']}',
            '{"data":[' . self::SAMPLE_TENDER . '],"numeroPagina":1}',
            '{"data":[' . \str_replace('"anoCompra":2026', '"anoCompra":"x"', self::SAMPLE_TENDER) . '],"paginasRestantes":0}',
            '{"data":[' . \str_replace('"anoCompra":2026', '"anoCompra":1.5', self::SAMPLE_TENDER) . '],"paginasRestantes":0}',
            '{"data":[' . \str_replace('"anoCompra":2026', '"anoCompra":9007199254740993', self::SAMPLE_TENDER) . '],"paginasRestantes":0}',
            '{"data":[' . \str_replace('"anoCompra":2026', '"anoCompra":99999999999999999999', self::SAMPLE_TENDER) . '],"paginasRestantes":0}',
        ];
        foreach ($badBodies as $body) {
            Http::$transport = static fn(): Reply => new Reply(200, $body, null);
            try {
                Pncp::listTenders($query);
                self::fail('expected exception');
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame(ApiErrorKind::Upstream, $e->kind);
            }
        }
    }

    public function testGetOrganValidationAndUpstreamErrors(): void
    {
        $bad = [
            [\str_repeat('1', 257), ApiErrorKind::InvalidArgument],
            ["\xff", ApiErrorKind::InvalidInput],
            ['123', ApiErrorKind::InvalidArgument],
            ['000000000000AA', ApiErrorKind::InvalidArgument],
        ];
        foreach ($bad as [$cnpj, $kind]) {
            try {
                Pncp::getOrgan($cnpj);
                self::fail('expected exception');
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame($kind, $e->kind);
            }
        }

        foreach (['not-json', '{"cnpj":"11222333000181","razaoSocial":"X","validado":true}', '{"cnpj":"11222333000181","razaoSocial":"X","statusAtivo":"yes","validado":true}'] as $body) {
            Http::$transport = static fn(): Reply => new Reply(200, $body, null);
            try {
                Pncp::getOrgan('11222333000181');
                self::fail('expected exception');
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame(ApiErrorKind::Upstream, $e->kind);
            }
        }
    }

    public function testRegistryAndReadersEdgeCases(): void
    {
        self::assertNull(Readers::optionalField('pncp.listTenders', [], 'opt', 'pncp.R2'));
        self::assertSame('ok', Readers::optionalField('pncp.listTenders', ['opt' => 'ok'], 'opt', 'pncp.R2'));

        $calls = [
            static fn() => PncpRegistry::calls()['pncp.listTenders'](['bad'], []),
            static fn() => Readers::requiredField('pncp.listTenders', ['startDate' => 1], 'startDate', 'pncp.R2'),
            static fn() => Readers::optionalField('pncp.listTenders', ['opt' => 1], 'opt', 'pncp.R2'),
            static fn() => Readers::requiredIntField('pncp.listTenders', ['modality' => 'x'], 'modality', 'pncp.R2'),
            static fn() => Readers::optionalIntField('pncp.listTenders', ['page' => 'x'], 'page', 'pncp.R2'),
        ];
        foreach ($calls as $call) {
            try {
                $call();
                self::fail('expected exception');
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame(ApiErrorKind::InvalidArgument, $e->kind);
            }
        }
    }
}
