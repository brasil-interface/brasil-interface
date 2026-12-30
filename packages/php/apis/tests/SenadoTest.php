<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Reply;
use BrasilInterface\Apis\Senado;
use PHPUnit\Framework\TestCase;

/** Senado reply-shape checks using the transport seam (senado.R5, senado.R7). */
final class SenadoTest extends TestCase
{
    protected function tearDown(): void
    {
        Http::$transport = null;
    }

    public function testMalformedRepliesAndBadFieldsAreUpstream(): void
    {
        Http::$transport = static fn(): Reply => new Reply(200, '[]', null);
        $this->expectKind(ApiErrorKind::Upstream, static fn(): array => Senado::listSenators(baseUrl: 'https://senado.example'));

        $badEmail = '{"DetalheParlamentar":{"Parlamentar":{"IdentificacaoParlamentar":'
            . '{"CodigoParlamentar":"5672","NomeParlamentar":"Alan Rick",'
            . '"NomeCompletoParlamentar":"Alan Rick Miranda","SexoParlamentar":"Masculino",'
            . '"UfParlamentar":"AC","EmailParlamentar":123}}}}';
        Http::$transport = static fn(): Reply => new Reply(200, $badEmail, null);
        $this->expectKind(ApiErrorKind::Upstream, static fn(): mixed => Senado::getSenator(5672, baseUrl: 'https://senado.example'));

        Http::$transport = static fn(): Reply => new Reply(200, '{}', null);
        $this->expectKind(ApiErrorKind::Upstream, static fn(): mixed => Senado::getMatter(160000, baseUrl: 'https://senado.example'));
    }

    /** @param \Closure(): mixed $call */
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
