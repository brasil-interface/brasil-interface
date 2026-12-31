<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Reply;
use BrasilInterface\Apis\Tcu;
use PHPUnit\Framework\TestCase;

/** tcu.listRulings and tcu.listDebarredCompanies with the transport seam. */
final class TcuTest extends TestCase
{
    private const RULING = '{"key":"ACORDAO-COMPLETO-0000001","tipo":"ACÓRDÃO","anoAcordao":"2025","titulo":"Acórdão 1/2025","numeroAcordao":"1","numeroAta":null,"colegiado":"Plenário","dataSessao":"01/02/2025","relator":"Relator Exemplo","situacao":"OFICIALIZADO","sumario":null,"urlArquivo":null,"urlArquivoPdf":null,"urlAcordao":null}';

    protected function tearDown(): void
    {
        Http::$transport = null;
    }

    public function testNonIntegerPaginationIsInvalidInput(): void
    {
        Http::$transport = static function (): never {
            self::fail('a request was made');
        };
        $this->expectKind(ApiErrorKind::InvalidInput, static fn(): array => Tcu::listRulings('0', 1, baseUrl: 'https://x.example'));
        $this->expectKind(ApiErrorKind::InvalidInput, static fn(): array => Tcu::listRulings(0, '1', baseUrl: 'https://x.example'));
    }

    public function testInvalidRulingRepliesAreUpstream(): void
    {
        $bodies = [
            '{}',
            '[42]',
            '[' . str_replace('01/02/2025', '2025-02-01', self::RULING) . ']',
            '[' . str_replace(',"sumario":null', '', self::RULING) . ']',
        ];
        foreach ($bodies as $body) {
            Http::$transport = static fn(): Reply => new Reply(200, $body, null);
            $this->expectKind(ApiErrorKind::Upstream, static fn(): array => Tcu::listRulings(0, 1, baseUrl: 'https://x.example'));
        }
    }

    public function testInvalidDebarredRepliesAreUpstream(): void
    {
        foreach (['{}', '[42]'] as $body) {
            Http::$transport = static fn(): Reply => new Reply(200, $body, null);
            $this->expectKind(ApiErrorKind::Upstream, static fn(): array => Tcu::listDebarredCompanies(baseUrl: 'https://x.example'));
        }
    }

    public function testNonCnpjRowsMissingOtherKeysAreSkipped(): void
    {
        Http::$transport = static fn(): Reply => new Reply(200, '[{"tipoRegistro":"CPF"}]', null);
        self::assertSame([], Tcu::listDebarredCompanies(baseUrl: 'https://x.example'));
    }

    private function expectKind(ApiErrorKind $kind, \Closure $call): void
    {
        try {
            $call();
            self::fail("expected {$kind->value}");
        } catch (BrasilInterfaceApiException $e) {
            self::assertSame($kind, $e->kind);
        }
    }
}
