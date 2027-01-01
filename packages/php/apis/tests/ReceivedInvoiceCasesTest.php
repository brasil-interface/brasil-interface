<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\Internal\Client;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Reply;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

/**
 * The cases of receivedInvoice that every language must answer alike.
 *
 * @phpstan-import-type Json from ReceivedInvoiceCases
 */
final class ReceivedInvoiceCasesTest extends TestCase
{
    private static ReceivedInvoiceServer $server;

    public static function setUpBeforeClass(): void
    {
        self::$server = new ReceivedInvoiceServer(ReceivedInvoiceCases::pem('server'), ReceivedInvoiceCases::pem('root'));
    }

    public static function tearDownAfterClass(): void
    {
        self::$server->stop();
    }

    protected function tearDown(): void
    {
        Http::$transport = null;
    }

    /** @return iterable<string, array{Json}> */
    public static function arguments(): iterable
    {
        return ReceivedInvoiceCases::of('arguments');
    }

    /**
     * Bad arguments stop before any request, and good ones send this one (receivedInvoice.R2 to R4).
     *
     * @param Json $case
     */
    #[DataProvider('arguments')]
    public function testArguments(array $case): void
    {
        self::$server->reply(ReceivedInvoiceCases::textOf(['text' => 'empty']));
        $expected = ReceivedInvoiceCases::object($case['expect']);
        if (isset($expected['error'])) {
            $error = ReceivedInvoiceCases::failure(static fn() => ReceivedInvoiceCases::call($case, self::$server->baseUrl));
            ReceivedInvoiceCases::assertError(ReceivedInvoiceCases::object($expected['error']), $error);
            self::assertSame([], self::$server->requests());

            return;
        }
        ReceivedInvoiceCases::call($case, self::$server->baseUrl);
        $wire = ReceivedInvoiceCases::object(ReceivedInvoiceCases::all()['request']);
        $requests = self::$server->requests();
        self::assertCount(1, $requests);
        $headers = ReceivedInvoiceCases::object($requests[0]['headers']);
        self::assertSame([
            'method' => $wire['method'],
            'path' => $wire['path'],
            'headers' => $headers,
            'body' => str_replace('{content}', ReceivedInvoiceCases::text($expected['sends']), ReceivedInvoiceCases::text($wire['body'])),
            'client' => 'EMPRESA INVENTADA:12ABC34501DE35',
        ], $requests[0]);
        self::assertEquals($wire['headers'], array_intersect_key($headers, ReceivedInvoiceCases::object($wire['headers'])));
    }

    /** @return iterable<string, array{Json}> */
    public static function addresses(): iterable
    {
        return ReceivedInvoiceCases::of('addresses');
    }

    /**
     * The address is one of a closed list (receivedInvoice.R1). Nothing is sent: the transport is another one here.
     *
     * @param Json $case
     */
    #[DataProvider('addresses')]
    public function testAddresses(array $case): void
    {
        $urls = [];
        Http::$transport = static function (string $url, Client $client, array $curl) use (&$urls): Reply {
            $urls[] = $url;
            self::assertSame(
                [true, 2, CURL_SSLVERSION_TLSv1_2, !str_contains($url, 'fazenda.gov.br')],
                [$curl[CURLOPT_SSL_VERIFYPEER] ?? null, $curl[CURLOPT_SSL_VERIFYHOST] ?? null, $curl[CURLOPT_SSLVERSION] ?? null, isset($curl[CURLOPT_CAINFO_BLOB])],
            );

            return new Reply(200, ReceivedInvoiceCases::textOf(['text' => 'empty']));
        };
        $expected = ReceivedInvoiceCases::object($case['expect']);
        if (isset($expected['error'])) {
            $error = ReceivedInvoiceCases::failure(static fn() => ReceivedInvoiceCases::call($case, null));
            ReceivedInvoiceCases::assertError(ReceivedInvoiceCases::object($expected['error']), $error);
        } else {
            ReceivedInvoiceCases::call($case, null);
        }
        self::assertSame(isset($expected['url']) ? [$expected['url']] : [], $urls);
    }

    /** @return iterable<string, array{Json, string}> */
    public static function replies(): iterable
    {
        foreach (ReceivedInvoiceCases::of('replies') as $id => [$case]) {
            foreach (array_keys(ReceivedInvoiceCases::object($case['expect'])) as $fn) {
                yield "{$id} {$fn}" => [$case, (string) $fn];
            }
        }
    }

    /**
     * Each reply gives this result or error, with one request (receivedInvoice.R4 to R10).
     *
     * @param Json $case
     */
    #[DataProvider('replies')]
    public function testReplies(array $case, string $fn): void
    {
        $reply = ReceivedInvoiceCases::object($case['reply']);
        $status = $reply['status'] ?? 200;
        self::assertIsInt($status);
        self::$server->reply(ReceivedInvoiceCases::bodyOf($reply), $status, ReceivedInvoiceCases::object($reply['headers'] ?? []));
        $expected = ReceivedInvoiceCases::object(ReceivedInvoiceCases::object($case['expect'])[$fn]);
        $run = static fn(): mixed => ReceivedInvoiceCases::call(['fn' => $fn, 'request' => $case['request'] ?? []], self::$server->baseUrl);
        if (isset($expected['error'])) {
            ReceivedInvoiceCases::assertError(ReceivedInvoiceCases::object($expected['error']), ReceivedInvoiceCases::failure($run));
        } else {
            $got = json_decode(json_encode($run(), JSON_THROW_ON_ERROR), true);
            self::assertEquals(ReceivedInvoiceCases::returnsOf($expected['returns'], $reply), $got);
        }
        self::assertCount(1, self::$server->requests());
    }
}
