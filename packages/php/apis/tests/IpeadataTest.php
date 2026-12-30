<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\Ipeadata;
use PHPUnit\Framework\TestCase;

final class IpeadataTest extends TestCase
{
    private const FULL_META = '{"SERCODIGO":"S","SERNOME":"Name","SERCOMENTARIO":null,'
        . '"SERATUALIZACAO":"2026-01-01T00:00:00Z","BASNOME":"Macro","FNTSIGLA":"IBGE",'
        . '"FNTNOME":"IBGE","FNTURL":"www.ibge.gov.br","PERNOME":"Mensal","UNINOME":"-",'
        . '"MULNOME":null,"SERSTATUS":"A","TEMCODIGO":9,"PAICODIGO":"BRA","SERNUMERICA":false}';

    /** @return array{string, \Closure(): void} */
    private static function serve(string $body, int $status = 200): array
    {
        $server = \stream_socket_server('tcp://127.0.0.1:0', $errno, $errstr);
        if ($server === false) {
            self::fail("listen failed: {$errstr}");
        }
        $name = \stream_socket_get_name($server, false);
        $base = "http://{$name}";
        $pid = \pcntl_fork();
        if ($pid === 0) {
            $conn = \stream_socket_accept($server, 5);
            if ($conn !== false) {
                \fread($conn, 4096);
                $len = \strlen($body);
                \fwrite($conn, "HTTP/1.1 {$status} OK\r\nContent-Type: application/json\r\nContent-Length: {$len}\r\nConnection: close\r\n\r\n{$body}");
                \fclose($conn);
            }
            \fclose($server);
            exit(0);
        }
        \fclose($server);

        return [$base, static function () use ($pid): void {
            \pcntl_waitpid($pid, $st);
        }];
    }

    private static function assertUpstream(callable $call, string $body): void
    {
        [$base, $close] = self::serve($body);
        try {
            $call($base);
            self::fail('expected upstream');
        } catch (BrasilInterfaceApiException $e) {
            self::assertSame(ApiErrorKind::Upstream, $e->kind);
        } finally {
            $close();
        }
    }

    public function testEmptyCodeAndInvalidOptionsFailBeforeRequest(): void
    {
        foreach ([
            static fn() => Ipeadata::getMetadata(''),
            static fn() => Ipeadata::getMetadata(\str_repeat('x', 257)),
            static fn() => Ipeadata::getValues('PRECOS12_IPCA12', timeout: 0),
        ] as $call) {
            try {
                $call();
                self::fail('expected invalid_argument');
            } catch (BrasilInterfaceApiException $e) {
                self::assertSame(ApiErrorKind::InvalidArgument, $e->kind);
            }
        }
        try {
            Ipeadata::getMetadata("\x80");
            self::fail('expected invalid_input');
        } catch (BrasilInterfaceApiException $e) {
            self::assertSame(ApiErrorKind::InvalidInput, $e->kind);
            self::assertSame('ipeadata.R1', $e->rule);
        }
    }

    public function testMetadataAndValuesAndInvalidShapes(): void
    {
        [$baseEmpty, $closeEmpty] = self::serve('{"value":[]}');
        try {
            self::assertNull(Ipeadata::getMetadata('MISSING', baseUrl: $baseEmpty));
        } finally {
            $closeEmpty();
        }

        [$base, $close] = self::serve('{"value":[' . self::FULL_META . ']}');
        try {
            $meta = Ipeadata::getMetadata('S', baseUrl: $base);
            self::assertNotNull($meta);
            self::assertFalse($meta->numeric);
        } finally {
            $close();
        }

        [$baseNull, $closeNull] = self::serve('{"value":[' . \str_replace('false', 'null', self::FULL_META) . ']}');
        try {
            self::assertNull(Ipeadata::getMetadata('S', baseUrl: $baseNull)?->numeric);
        } finally {
            $closeNull();
        }

        $payload = '{"value":['
            . '{"SERCODIGO":"S","VALDATA":"1979-12-01T00:00:00-02:00","VALVALOR":7.6183E-09,"NIVNOME":"","TERCODIGO":""},'
            . '{"SERCODIGO":"S","VALDATA":"1980-01-01","VALVALOR":1.23e4,"NIVNOME":"","TERCODIGO":""},'
            . '{"SERCODIGO":"S","VALDATA":"1980-02-01","VALVALOR":-0.0,"NIVNOME":"","TERCODIGO":""},'
            . '{"SERCODIGO":"S","VALDATA":"1980-03-01","VALVALOR":null,"NIVNOME":"","TERCODIGO":""},'
            . '{"SERCODIGO":"S","VALDATA":"1980-04-01","VALVALOR":64360,"NIVNOME":"E","TERCODIGO":"1"},'
            . '{"SERCODIGO":"S","VALDATA":"1980-05-01","VALVALOR":12.50,"NIVNOME":"","TERCODIGO":""},'
            . '{"SERCODIGO":"S","VALDATA":"1980-06-01","VALVALOR":12.0,"NIVNOME":"","TERCODIGO":""},'
            . '{"SERCODIGO":"S","VALDATA":"1980-07-01","VALVALOR":0,"NIVNOME":"","TERCODIGO":""}'
            . ']}';
        [$baseVals, $closeVals] = self::serve($payload);
        try {
            $rows = Ipeadata::getValues('S', baseUrl: $baseVals);
            self::assertSame(
                ['0.0000000076183', '12300', '0', null, '64360', '12.5', '12', '0'],
                \array_map(static fn($r) => $r->value, $rows),
            );
        } finally {
            $closeVals();
        }

        self::assertUpstream(static fn(string $b) => Ipeadata::getMetadata('S', baseUrl: $b), '[]');
        self::assertUpstream(static fn(string $b) => Ipeadata::getMetadata('S', baseUrl: $b), '{}');
        self::assertUpstream(static fn(string $b) => Ipeadata::getMetadata('S', baseUrl: $b), '{"value":["x"]}');
        self::assertUpstream(static fn(string $b) => Ipeadata::getMetadata('S', baseUrl: $b), '{"value":[' . self::FULL_META . ',' . self::FULL_META . ']}');
        self::assertUpstream(static fn(string $b) => Ipeadata::getMetadata('S', baseUrl: $b), '{"value":[' . \str_replace(',"SERNUMERICA":false', '', self::FULL_META) . ']}');
        self::assertUpstream(static fn(string $b) => Ipeadata::getMetadata('S', baseUrl: $b), '{"value":[' . \str_replace('false', '"yes"', self::FULL_META) . ']}');
        self::assertUpstream(static fn(string $b) => Ipeadata::getMetadata('S', baseUrl: $b), '{"value":[' . \str_replace('"TEMCODIGO":9', '"TEMCODIGO":1.5', self::FULL_META) . ']}');
        self::assertUpstream(static fn(string $b) => Ipeadata::getMetadata('S', baseUrl: $b), '{"value":[' . \str_replace('"TEMCODIGO":9', '"TEMCODIGO":2147483648', self::FULL_META) . ']}');
        self::assertUpstream(static fn(string $b) => Ipeadata::getValues('S', baseUrl: $b), '{"value":["x"]}');
        self::assertUpstream(static fn(string $b) => Ipeadata::getValues('S', baseUrl: $b), '{"value":[{"SERCODIGO":"S","VALDATA":"bad","VALVALOR":1,"NIVNOME":"","TERCODIGO":""}]}');
        self::assertUpstream(static fn(string $b) => Ipeadata::getValues('S', baseUrl: $b), '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":"1","NIVNOME":"","TERCODIGO":""}]}');
        self::assertUpstream(static fn(string $b) => Ipeadata::getValues('S', baseUrl: $b), '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":{},"NIVNOME":"","TERCODIGO":""}]}');
        self::assertUpstream(static fn(string $b) => Ipeadata::getValues('S', baseUrl: $b), '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":1e325,"NIVNOME":"","TERCODIGO":""}]}');
    }
}
