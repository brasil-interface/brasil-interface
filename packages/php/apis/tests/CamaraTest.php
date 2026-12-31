<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\Camara;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Reply;
use PHPUnit\Framework\TestCase;

/** camara edge cases not reached by recorded fixtures. */
final class CamaraTest extends TestCase
{
    private const DEPUTY_SUMMARY = '{"id":220538,"nome":"Dep","siglaPartido":"PT","siglaUf":"RR","idLegislatura":57,"urlFoto":null,"email":null}';
    private const DEPUTY_STATUS = '{"nome":"Dep","siglaPartido":"PT","siglaUf":"RR","idLegislatura":57,"situacao":"Exercicio","email":"dep@camara.leg.br","urlFoto":null,"gabinete":null}';
    private const DEPUTY = '{"id":220538,"nomeCivil":"Nome","ultimoStatus":' . self::DEPUTY_STATUS . ',"escolaridade":null,"ufNascimento":null,"municipioNascimento":null,"urlWebsite":null}';
    private const BILL = '{"id":2196833,"siglaTipo":"PEC","codTipo":136,"numero":45,"ano":2019,"ementa":"Ementa","dataApresentacao":null,"descricaoTipo":null,"ementaDetalhada":null,"keywords":null,"statusProposicao":null,"urlInteiroTeor":null}';

    protected function tearDown(): void
    {
        Http::$transport = null;
    }

    public function testBillTypeInvalidUtf8IsInvalidInput(): void
    {
        Http::$transport = static function (): never {
            self::fail('a request was made');
        };
        $this->expectKind(ApiErrorKind::InvalidInput, fn() => Camara::listBills("\xED\xA0\x80PL", 2023, 1, baseUrl: 'https://x.example'));
        $this->expectKind(ApiErrorKind::InvalidArgument, fn() => Camara::listBills(\str_repeat('x', 257), 2023, 1, baseUrl: 'https://x.example'));
        $this->expectKind(ApiErrorKind::InvalidArgument, fn() => Camara::listBills("\u{0131}\u{017F}", 2023, 1, baseUrl: 'https://x.example'));
        $this->expectKind(ApiErrorKind::InvalidInput, fn() => Camara::listBills('PL', 2024, '1', baseUrl: 'https://x.example'));
        $this->expectKind(ApiErrorKind::InvalidArgument, fn() => Camara::getDeputy('1', baseUrl: 'https://x.example'));
        $this->expectKind(ApiErrorKind::InvalidArgument, fn() => Camara::getDeputy(0, baseUrl: 'https://x.example'));
        $this->expectKind(ApiErrorKind::InvalidArgument, fn() => Camara::getDeputy(9007199254740992, baseUrl: 'https://x.example'));
    }

    public function testDirectEmailNullCabinetAndNullBillStatus(): void
    {
        $this->answer('{"dados":' . self::DEPUTY . '}');
        $deputy = Camara::getDeputy(220538, baseUrl: 'https://camara.example');
        self::assertSame('dep@camara.leg.br', $deputy?->email);

        $noEmail = \str_replace('"email":"dep@camara.leg.br"', '"email":null', self::DEPUTY);
        $this->answer('{"dados":' . $noEmail . '}');
        self::assertNull(Camara::getDeputy(220538, baseUrl: 'https://camara.example')?->email);

        $this->answer('{"dados":' . self::BILL . '}');
        $bill = Camara::getBill(2196833, baseUrl: 'https://camara.example');
        self::assertNull($bill?->status);
        self::assertNull($bill?->statusBody);
    }

    /** @return iterable<string, array{string}> */
    public static function badListBodies(): iterable
    {
        yield 'missing dados' => ['{}'];
        yield 'dados not array' => ['{"dados":{}}'];
        yield 'row not object' => ['{"dados":[1],"links":[]}'];
        yield 'missing id' => ['{"dados":[{"nome":"Dep"}]}'];
        yield 'id zero' => ['{"dados":[' . \str_replace('"id":220538', '"id":0', self::DEPUTY_SUMMARY) . ']}'];
        yield 'id too large' => ['{"dados":[' . \str_replace('"id":220538', '"id":9007199254740992', self::DEPUTY_SUMMARY) . ']}'];
        yield 'urlFoto missing' => ['{"dados":[' . \str_replace(',"urlFoto":null', '', self::DEPUTY_SUMMARY) . ']}'];
        yield 'urlFoto int' => ['{"dados":[' . \str_replace('"urlFoto":null', '"urlFoto":1', self::DEPUTY_SUMMARY) . ']}'];
    }

    #[\PHPUnit\Framework\Attributes\DataProvider('badListBodies')]
    public function testBadDeputyListShapesAreUpstream(string $body): void
    {
        $this->answer($body);
        $this->expectKind(ApiErrorKind::Upstream, fn() => Camara::listDeputies('RR', baseUrl: 'https://camara.example'));
    }

    /** @return iterable<string, array{string}> */
    public static function badBillListBodies(): iterable
    {
        yield 'dados not array' => ['{"dados":{}}'];
        yield 'row not object' => ['{"dados":[1],"links":[]}'];
    }

    #[\PHPUnit\Framework\Attributes\DataProvider('badBillListBodies')]
    public function testBadBillListShapesAreUpstream(string $body): void
    {
        $this->answer($body);
        $this->expectKind(ApiErrorKind::Upstream, fn() => Camara::listBills('PEC', 2023, 1, baseUrl: 'https://camara.example'));
    }

    public function testBadDetailShapesAreUpstream(): void
    {
        foreach ([
            '{"dados":1}',
            '{"dados":' . \str_replace('"ultimoStatus":' . self::DEPUTY_STATUS, '"ultimoStatus":null', self::DEPUTY) . '}',
            '{"dados":' . \str_replace('"gabinete":null', '"gabinete":1', self::DEPUTY) . '}',
            '{"dados":' . \str_replace(',"gabinete":null', '', self::DEPUTY) . '}',
        ] as $body) {
            $this->answer($body);
            $this->expectKind(ApiErrorKind::Upstream, fn() => Camara::getDeputy(220538, baseUrl: 'https://camara.example'));
        }

        foreach ([
            '{"dados":1}',
            '{"dados":' . \str_replace('"statusProposicao":null', '"statusProposicao":1', self::BILL) . '}',
        ] as $body) {
            $this->answer($body);
            $this->expectKind(ApiErrorKind::Upstream, fn() => Camara::getBill(2196833, baseUrl: 'https://camara.example'));
        }
    }

    private function answer(string $body, int $status = 200): void
    {
        Http::$transport = static fn(): Reply => new Reply($status, $body, null);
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
