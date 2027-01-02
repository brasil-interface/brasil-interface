<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\DcaQuery;
use BrasilInterface\Apis\Generated\SiconfiRegistry;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Reply;
use BrasilInterface\Apis\Periodicity;
use BrasilInterface\Apis\RgfQuery;
use BrasilInterface\Apis\RreoQuery;
use BrasilInterface\Apis\Siconfi;
use BrasilInterface\Apis\StatementType;
use PHPUnit\Framework\TestCase;

/** SICONFI validation, options, pagination and shape tests. */
final class SiconfiTest extends TestCase
{
    protected function tearDown(): void
    {
        Http::$transport = null;
    }

    public function testValidationAndOptionErrorsFailBeforeAnyRequest(): void
    {
        Http::$transport = static function (): never {
            self::fail('a request was made');
        };
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R4', static fn() => Siconfi::getRreo(new RreoQuery(0, 1, 35)));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R7', static fn() => Siconfi::getRreo(new RreoQuery(2024, 1, 35, annex: str_repeat('a', 257))));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R7', static fn() => Siconfi::getRreo(new RreoQuery(2024, 1, 35, annex: "a\xED\xA0\x80")));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R7', static fn() => Siconfi::getRreo(new RreoQuery(2024, 1, 35, annex: '   ')));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R5', static fn() => Siconfi::getRgf(new RgfQuery(0, 1, 35, 'E')));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R5', static fn() => Siconfi::getRgf(new RgfQuery(2024, 1, 35, str_repeat('E', 257))));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R5', static fn() => Siconfi::getRgf(new RgfQuery(2024, 1, 35, "E\xED\xA0\x80")));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R5', static fn() => Siconfi::getRgf(new RgfQuery(2024, 1, 35, 'EE')));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R5', static fn() => Siconfi::getRgf(new RgfQuery(2024, 3, 35, 'E', periodicity: Periodicity::Semestral)));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R6', static fn() => Siconfi::getDca(new DcaQuery(0, 35)));
    }

    public function testPaginationAnnexAndShapePathsAreEnforced(): void
    {
        $this->answer('[]');
        $this->expectRule(ApiErrorKind::Upstream, 'siconfi.R2', static fn() => Siconfi::listEntities());

        $this->answer('{"items":[],"hasMore":"yes"}');
        $this->expectRule(ApiErrorKind::Upstream, 'siconfi.R2', static fn() => Siconfi::listEntities());

        $this->answer('{"items":{},"hasMore":false}');
        $this->expectRule(ApiErrorKind::Upstream, 'siconfi.R2', static fn() => Siconfi::listEntities());

        $this->answer('{"items":[],"hasMore":true}');
        $this->expectRule(ApiErrorKind::Upstream, 'siconfi.R2', static fn() => Siconfi::listEntities());

        $this->answer('{"items":[{}],"hasMore":true}');
        $this->expectRule(ApiErrorKind::Upstream, 'siconfi.R2', static fn() => Siconfi::listEntities());

        $this->answer('{"items":[{"cod_ibge":1,"ente":"U","capital":"9","regiao":"BR","uf":null,"esfera":"U","exercicio":2024,"populacao":1,"cnpj":"00000000000100"}],"hasMore":false}');
        $this->expectRule(ApiErrorKind::Upstream, 'siconfi.R3', static fn() => Siconfi::listEntities());

        $this->answer('{"items":[{"cod_ibge":"x","ente":"U","capital":"0","regiao":"BR","uf":null,"esfera":"U","exercicio":2024,"populacao":1,"cnpj":"00000000000100"}],"hasMore":false}');
        $this->expectRule(ApiErrorKind::Upstream, 'C-ERR-2', static fn() => Siconfi::listEntities());

        $this->answer('{"items":[{"cod_ibge":-1,"ente":"U","capital":"0","regiao":"BR","uf":null,"esfera":"U","exercicio":2024,"populacao":1,"cnpj":"00000000000100"}],"hasMore":false}');
        $this->expectRule(ApiErrorKind::Upstream, 'C-ERR-2', static fn() => Siconfi::listEntities());

        $this->answer('{"items":[{"cod_ibge":1,"ente":"U","capital":"0","regiao":"BR","esfera":"U","exercicio":2024,"populacao":1,"cnpj":"00000000000100"}],"hasMore":false}');
        $this->expectRule(ApiErrorKind::Upstream, 'C-ERR-2', static fn() => Siconfi::listEntities());

        $this->answer('{"items":["x"],"hasMore":false}');
        $this->expectRule(ApiErrorKind::Upstream, 'C-ERR-2', static fn() => Siconfi::listEntities());
        $this->expectRule(ApiErrorKind::Upstream, 'C-ERR-2', static fn() => Siconfi::getRreo(new RreoQuery(2024, 1, 35)));
        $this->expectRule(ApiErrorKind::Upstream, 'C-ERR-2', static fn() => Siconfi::getRgf(new RgfQuery(2024, 1, 35, 'E')));
        $this->expectRule(ApiErrorKind::Upstream, 'C-ERR-2', static fn() => Siconfi::getDca(new DcaQuery(2024, 35)));

        $this->answer('{"items":[{"exercicio":2024,"demonstrativo":"RREO Simplificado","periodo":1,"periodicidade":"B","instituicao":"SP","cod_ibge":35,"uf":"SP","populacao":1,"anexo":"RREO-Anexo 01","esfera":"E","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":10}],"hasMore":false}');
        self::assertCount(1, Siconfi::getRreo(new RreoQuery(2024, 1, 35, statementType: StatementType::Simplified, annex: 'RREO-Anexo 01')));

        $this->answer('{"items":[{"exercicio":2024,"periodo":1,"periodicidade":"S","instituicao":"C","cod_ibge":4305371,"uf":"RS","co_poder":"E","populacao":1,"anexo":"RGF-Anexo 01","esfera":"M","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":-1.5}],"hasMore":false}');
        self::assertCount(1, Siconfi::getRgf(new RgfQuery(2024, 1, 4305371, 'e', periodicity: Periodicity::Semestral, statementType: StatementType::Simplified, annex: 'RGF-Anexo 01')));

        $seen = '';
        Http::$transport = static function (string $url) use (&$seen): Reply {
            $seen = $url;

            return new Reply(200, '{"items":[{"exercicio":2023,"instituicao":"SP","cod_ibge":35,"uf":"SP","anexo":"DCA-Anexo I-AB","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":0,"populacao":1}],"hasMore":false}', null);
        };
        self::assertCount(1, Siconfi::getDca(new DcaQuery(2023, 35, annex: 'DCA-Anexo I-AB!')));
        self::assertStringContainsString('no_anexo=DCA-Anexo%20I-AB%21', $seen);
    }

    public function testRegistryRejectsInvalidQueryObjectsAndFields(): void
    {
        $calls = SiconfiRegistry::calls();
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R4', static fn() => $calls['siconfi.getRreo'](['bad'], []));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R5', static fn() => $calls['siconfi.getRgf'](['bad'], []));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R6', static fn() => $calls['siconfi.getDca'](['bad'], []));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'C-OPT-1', static fn() => $calls['siconfi.getRreo']([(object) ['year' => 2024, 'extra' => 1]], []));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'C-OPT-1', static fn() => $calls['siconfi.getRgf']([(object) ['year' => 2024, 'extra' => 1]], []));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'C-OPT-1', static fn() => $calls['siconfi.getDca']([(object) ['year' => 2023, 'extra' => 1]], []));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R4', static fn() => $calls['siconfi.getRreo']([(object) ['year' => 'bad', 'period' => 1, 'entityCode' => 35]], []));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R4', static fn() => $calls['siconfi.getRreo']([(object) ['year' => 2024, 'period' => 1, 'entityCode' => 35, 'statementType' => 'bad']], []));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R4', static fn() => $calls['siconfi.getRreo']([(object) ['year' => 2024, 'period' => 1, 'entityCode' => 35, 'statementType' => 1]], []));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R4', static fn() => $calls['siconfi.getRreo']([(object) ['year' => 2024, 'period' => 1, 'entityCode' => 35, 'annex' => 1]], []));
        $this->expectRule(ApiErrorKind::InvalidArgument, 'siconfi.R5', static fn() => $calls['siconfi.getRgf']([(object) ['year' => 2024, 'period' => 1, 'entityCode' => 35, 'power' => 1]], []));
    }

    private function answer(string $body): void
    {
        Http::$transport = static fn(): Reply => new Reply(200, $body, null);
    }

    /** @param callable(): mixed $call */
    private function expectRule(ApiErrorKind $kind, string $rule, callable $call): void
    {
        try {
            $call();
            self::fail("expected {$rule}");
        } catch (BrasilInterfaceApiException $e) {
            self::assertSame($kind, $e->kind);
            self::assertSame($rule, $e->rule);
        }
    }
}
