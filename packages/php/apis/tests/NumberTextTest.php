<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\Internal\Client;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Reply;
use BrasilInterface\Apis\Internal\Respond;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\Attributes\RunInSeparateProcess;
use PHPUnit\Framework\TestCase;

/**
 * The clients that keep the digits of a number read it as a text that starts with the key of the call. Nothing a reply
 * sends may pass for such a number, and such a number may not pass for a text.
 */
final class NumberTextTest extends TestCase
{
    private const SPEC = __DIR__ . '/../../../../spec';

    /** The key of the last call. */
    private string $key = '';

    protected function tearDown(): void
    {
        Http::$transport = null;
    }

    /**
     * Each function that keeps the digits: a shared case with a good reply, a number field and a text field of it.
     *
     * @return iterable<string, array{string, string, string}>
     */
    public static function functions(): iterable
    {
        yield 'bcbFocus' => ['bcbFocus.getExpectations.0001', 'Media', 'Indicador'];
        yield 'bcbPtax' => ['bcbPtax.getRate.0001', 'cotacaoCompra', 'dataHoraCotacao'];
        yield 'bcbRates daily' => ['bcbRates.listDailyRates.0001', 'TaxaJurosAoMes', 'InstituicaoFinanceira'];
        yield 'bcbRates home loan' => ['bcbRates.listHomeLoanRates.0001', 'Posicao', 'InstituicaoFinanceira'];
        yield 'brasilApi' => ['brasilApi.rates.0001', 'valor', 'nome'];
        yield 'ipeadata metadata' => ['ipeadata.getMetadata.0001', 'TEMCODIGO', 'SERNOME'];
        yield 'ipeadata values' => ['ipeadata.getValues.0001', 'VALVALOR', 'NIVNOME'];
        yield 'pncp' => ['pncp.listTenders.0001', 'anoCompra', 'numeroCompra'];
        yield 'siconfi' => ['siconfi.getRreo.0001', 'valor', 'conta'];
        yield 'aneel flags' => ['aneel.listTariffFlags.0001', '_id', 'NomBandeiraAcionada'];
        yield 'aneel datasets' => ['aneel.searchDatasets.0001', 'num_resources', 'notes'];
        yield 'transferegov' => ['transferegov.listActionPlans.0001', 'id_plano_acao', 'codigo_plano_acao'];
    }

    #[DataProvider('functions')]
    public function testNothingInAReplyPassesForANumber(string $case, string $number, string $text): void
    {
        [$line, $body] = self::caseOf($case);
        self::assertArrayHasKey('returns', $this->answer($line, $body));

        // What a server could send if it had learned the key of an earlier call: as a value, and as a key.
        $forged = [
            '"' . $number . '":"' . $this->key . '5"',
            '"' . $number . '":{"' . $this->key . '":"5"}',
            '"' . $number . '":"5"',
            '"' . $this->key . $number . '":5',
        ];
        foreach ($forged as $field) {
            $before = $this->key;
            $this->assertUpstream($this->answer($line, self::withField($body, $number, $field)), $field);
            self::assertNotSame($before, $this->key);
        }
    }

    #[DataProvider('functions')]
    public function testANumberDoesNotPassForAText(string $case, string $number, string $text): void
    {
        [$line, $body] = self::caseOf($case);

        $this->assertUpstream($this->answer($line, self::withField($body, $text, '"' . $text . '":5')), $text);
    }

    /** `{5: 6}` is not JSON, and it must not become JSON when its numbers are written as texts. */
    public function testANumberIsNotAKeyOfAnObject(): void
    {
        $client = Http::client('f', 'https://example.invalid', null, 10, null);
        foreach (['{5:6}', '{5 :6}', "{\"a\":1,-1.5e3\r\n\t:6}", '[{12:{}}]'] as $body) {
            self::assertNull(Http::decodeKeepingNumbers($client, $body), $body);
        }
        self::assertEquals((object) ['5' => "{$client->numberKey}6"], Http::decodeKeepingNumbers($client, '{"5":6}'));
    }

    /**
     * A long number as a key, with a lot of space before its colon, is read once, also where PCRE has no JIT. A process of
     * its own: PHP keeps a pattern that an earlier test compiled with the JIT.
     */
    #[RunInSeparateProcess]
    public function testALongNumberAsAKeyIsReadInLinearTime(): void
    {
        $client = Http::client('f', 'https://example.invalid', null, 10, null);
        $body = '{' . \str_repeat('1', 4000) . \str_repeat(' ', 1 << 20) . ':1}';
        $jit = (string) \ini_get('pcre.jit');
        \ini_set('pcre.jit', '0');
        try {
            $start = \hrtime(true);
            self::assertNull(Http::decodeKeepingNumbers($client, $body));
            self::assertLessThan(1e9, \hrtime(true) - $start);
        } finally {
            \ini_set('pcre.jit', $jit);
        }
    }

    public function testAListOfNumbersTakesLittleMemory(): void
    {
        $client = Http::client('f', 'https://example.invalid', null, 10, null);
        $body = '[' . \implode(',', \array_fill(0, 50000, '1.25')) . ']';
        $before = \memory_get_usage();
        $list = Http::decodeKeepingNumbers($client, $body);

        self::assertIsArray($list);
        // 80 bytes for each number, with its place in the list. An object for each one takes over 400.
        self::assertLessThan(50000 * 120, \memory_get_usage() - $before);
    }

    /** @param array<mixed> $answer */
    private function assertUpstream(array $answer, string $message): void
    {
        $error = $answer['error'] ?? null;
        self::assertIsArray($error, $message);
        self::assertSame('upstream', $error['kind'] ?? null, $message);
        self::assertStringNotContainsString($this->key, (string) \json_encode($answer));
    }

    /** @return array<mixed> */
    private function answer(string $line, string $body): array
    {
        Http::$transport = function (string $url, Client $client) use ($body): Reply {
            self::assertStringNotContainsString($client->numberKey, $url . $client->userAgent);
            $this->key = $client->numberKey;

            return new Reply(200, $body, null);
        };

        return Respond::line($line);
    }

    /** The body with every field of that name replaced. */
    private static function withField(string $body, string $name, string $field): string
    {
        $changed = \preg_replace('/"' . $name . '"\s*:\s*(?:"(?:[^"\\\\]|\\\\.)*"|null|[-+.0-9eE]+)/', $field, $body, -1, $count);
        self::assertGreaterThan(0, $count);

        return (string) $changed;
    }

    /** @return array{string, string} the request line of a shared case, and the body of its last reply */
    private static function caseOf(string $id): array
    {
        [$domain] = \explode('.', $id);
        foreach (self::listOf(self::read("cases/{$domain}.json")->cases ?? null) as $case) {
            if (!$case instanceof \stdClass || ($case->id ?? null) !== $id || !\is_string($case->fixture ?? null)) {
                continue;
            }
            $exchanges = self::listOf(self::read("domains/{$domain}/fixtures/{$case->fixture}.json", false));
            $last = $exchanges[\count($exchanges) - 1] ?? null;
            $response = $last instanceof \stdClass ? ($last->response ?? null) : null;
            $body = $response instanceof \stdClass ? ($response->body ?? null) : null;
            $line = ['fn' => $case->fn ?? null, 'args' => $case->args ?? [], 'options' => $case->options ?? new \stdClass()];

            return [(string) \json_encode($line), \is_string($body) ? $body : (string) \json_encode($body, \JSON_PRESERVE_ZERO_FRACTION)];
        }

        self::fail("no case {$id} with a fixture");
    }

    /** @return ($object is true ? \stdClass : mixed) */
    private static function read(string $path, bool $object = true): mixed
    {
        $value = \json_decode((string) \file_get_contents(self::SPEC . '/' . $path));
        if ($object) {
            self::assertInstanceOf(\stdClass::class, $value);
        }

        return $value;
    }

    /** @return list<mixed> */
    private static function listOf(mixed $value): array
    {
        self::assertIsArray($value);

        return \array_values($value);
    }
}
