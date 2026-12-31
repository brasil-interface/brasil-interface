<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ActionPlanQuery;
use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Reply;
use BrasilInterface\Apis\Transferegov;
use PHPUnit\Framework\TestCase;

/** Covers TransfereGov validation and upstream shape branches not reached by fixtures. */
final class TransferegovTest extends TestCase
{
    protected function tearDown(): void
    {
        Http::$transport = null;
    }

    public function testInvalidUtf8CnpjIsInvalidArgument(): void
    {
        try {
            Transferegov::listActionPlans(new ActionPlanQuery(beneficiaryCnpj: "\xC3"));
            self::fail('expected invalid_argument');
        } catch (BrasilInterfaceApiException $e) {
            self::assertSame(ApiErrorKind::InvalidArgument, $e->kind);
            self::assertSame('beneficiaryCnpj', $e->field);
        }
    }

    public function testNonObjectRowAndMissingOptionalFieldAreUpstream(): void
    {
        $missingOptional = '[{"id_plano_acao":1,"codigo_plano_acao":"c","ano_plano_acao":2024,"modalidade_plano_acao":"Especial","situacao_plano_acao":"CIENTE","cnpj_beneficiario_plano_acao":"11222333000181","nome_beneficiario_plano_acao":"N","uf_beneficiario_plano_acao":"MG","nome_parlamentar_emenda_plano_acao":"P","ano_emenda_parlamentar_plano_acao":"2024","codigo_parlamentar_emenda_plano_acao":"1","sequencial_emenda_parlamentar_plano_acao":1,"numero_emenda_parlamentar_plano_acao":"1","codigo_emenda_parlamentar_formatado_plano_acao":"1","valor_custeio_plano_acao":0,"valor_investimento_plano_acao":0,"id_programa":1}]';
        foreach (['["x"]', $missingOptional] as $body) {
            Http::$transport = static fn(): Reply => new Reply(200, $body);
            try {
                Transferegov::listActionPlans(new ActionPlanQuery(), baseUrl: 'https://example.test');
                self::fail('expected upstream');
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame(ApiErrorKind::Upstream, $e->kind);
            }
        }
    }
}
