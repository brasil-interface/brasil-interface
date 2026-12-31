<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\ReceivedInvoice;
use BrasilInterface\Apis\ReceivedInvoiceGetByKeyRequest;
use BrasilInterface\Apis\ReceivedInvoiceGetByNsuRequest;
use BrasilInterface\Apis\ReceivedInvoiceListSinceRequest;
use PHPUnit\Framework\Assert;

/**
 * The cases of receivedInvoice that every language must answer alike. `about`, at the top of
 * spec/domains/receivedInvoice/cases.json, says how to read them.
 *
 * @phpstan-type Json array<mixed>
 */
final class ReceivedInvoiceCases
{
    /**
     * What PHP can pass. An unknown name is an error of PHP itself, and so is a value of another type, a null request or a null
     * `nsu` or `key`. OpenSSL does not check the version of a certificate.
     */
    private const NEEDS = ['nullField', 'anyEnvironment', 'refusesWeakKey'];
    private const NULL_IS_A_TYPE_ERROR = ['null-nsu', 'null-key'];

    /** @var ?Json */
    private static ?array $all = null;
    /** @var array<string, string> */
    private static array $pems = [];

    /** @return Json */
    public static function all(): array
    {
        return self::$all ??= self::object(json_decode((string) file_get_contents(dirname(__DIR__, 4) . '/spec/domains/receivedInvoice/cases.json'), true, 512, JSON_THROW_ON_ERROR));
    }

    /** @return Json */
    public static function object(mixed $value): array
    {
        Assert::assertIsArray($value);

        return $value;
    }

    public static function text(mixed $value): string
    {
        Assert::assertIsString($value);

        return $value;
    }

    /**
     * The cases of a list that PHP can run, by their id.
     *
     * @return iterable<string, array{Json}>
     */
    public static function of(string $list): iterable
    {
        foreach (self::object(self::all()[$list]) as $case) {
            $case = self::object($case);
            $id = self::text($case['id']);
            $needs = array_map(self::text(...), self::object($case['needs'] ?? []));
            if (array_diff($needs, self::NEEDS) === [] && !in_array($id, self::NULL_IS_A_TYPE_ERROR, true)) {
                yield $id => [$case];
            }
        }
    }

    /** The PEM texts of this run, by the names of the cases. */
    public static function pem(string $name): string
    {
        if (self::$pems === []) {
            $root = InventedCertificates::issue('Invented Company Root CA');
            $middle = InventedCertificates::issue('Invented Company CA', $root);
            $company = InventedCertificates::issue('EMPRESA INVENTADA:12ABC34501DE35', $middle);
            $serverRoot = InventedCertificates::issue('Invented Server CA');
            // Too small on purpose: the TLS must refuse it.
            $weak = InventedCertificates::issue('EMPRESA FRACA INVENTADA', $middle, rsaBits: 1024);
            $given = self::object(self::all()['pemTexts']);
            self::$pems = [
                'openBlock' => self::text($given['openBlock']),
                'bag' => self::text($given['bag']),
                'mark' => self::text($given['mark']),
                'damagedKey' => InventedCertificates::damagedKey($company[1]),
                'badCurveKey' => InventedCertificates::damaged($company[1], '2a8648ce3d030107', '2a8648ce3d030109', label: 'PRIVATE KEY'),
                'root' => $root[0],
                'middle' => $middle[0],
                'company' => $company[0],
                'serverRoot' => $serverRoot[0],
                'brokenMiddle' => (string) preg_replace('/\n.{20}/', "\nAAAA", $middle[0], 1),
                'damaged' => InventedCertificates::damaged($company[0], '30', '31', 4),
                'weak' => $weak[0],
                'weakKey' => $weak[1],
                'companyKey' => $company[1],
                'strangerKey' => InventedCertificates::issue('OUTRA EMPRESA INVENTADA', $middle)[1],
                'companyKeyEncrypted' => InventedCertificates::encrypted($company[1]),
                'rsaKey' => InventedCertificates::issue('RSA INVENTADA', rsaBits: 2048)[1],
                'server' => implode('', InventedCertificates::issue('127.0.0.1', $serverRoot, '127.0.0.1')),
                'serverOfAnotherHost' => implode('', InventedCertificates::issue('127.0.0.2', $serverRoot, '127.0.0.2')),
            ];
        }

        return self::$pems[$name];
    }

    /**
     * The fields with each PEM in the place of its names.
     *
     * @param Json $fields
     * @return Json
     */
    private static function filled(array $fields): array
    {
        return array_map(static fn(mixed $value): mixed => is_array($value)
            ? implode('', array_map(static fn(mixed $name): string => self::pem(self::text($name)), self::object($value['pem'])))
            : $value, $fields);
    }

    /** @param Json $change */
    public static function request(string $fn, array $change = []): object
    {
        $base = self::object(self::all()['base']);
        $class = ['listSince' => ReceivedInvoiceListSinceRequest::class, 'getByNsu' => ReceivedInvoiceGetByNsuRequest::class, 'getByKey' => ReceivedInvoiceGetByKeyRequest::class][$fn] ?? self::class;

        return new \ReflectionClass($class)->newInstanceArgs(self::filled([...self::object($base['request']), ...self::object($base[$fn]), ...$change]));
    }

    /**
     * Calls the function of a case. With a base URL, against the fake server there.
     *
     * @param Json $case
     * @param Json $options
     */
    public static function call(array $case, ?string $baseUrl, array $options = []): mixed
    {
        $fn = self::text($case['fn'] ?? 'listSince');
        $given = $baseUrl === null ? [] : ['baseUrl' => $baseUrl, ...self::object(self::object(self::all()['base'])['options'])];
        $request = self::request($fn, self::object($case['request'] ?? []));

        return new \ReflectionMethod(ReceivedInvoice::class, $fn)
            ->invokeArgs(null, ['request' => $request, ...self::filled([...$given, ...self::object($case['options'] ?? []), ...$options])]);
    }

    /**
     * The text of a reply or a document.
     *
     * @param Json $recipe
     */
    public static function textOf(array $recipe): string
    {
        $text = self::text(self::object(self::all()['texts'])[self::text($recipe['text'])] ?? $recipe['text']);
        foreach (self::object($recipe['replace'] ?? []) as $change) {
            [$old, $new] = array_map(self::text(...), array_values(self::object($change)));
            $text = self::replaced($text, $old, $new);
        }
        if (isset($recipe['fill'])) {
            [$mark, $by, $times] = array_values(self::object($recipe['fill']));
            Assert::assertIsInt($times);
            $text = self::replaced($text, self::text($mark), str_repeat(self::text($by), $times));
        }
        $size = $recipe['padTo'] ?? 0;
        Assert::assertIsInt($size);

        return str_pad($text, $size);
    }

    private static function replaced(string $text, string $old, string $new): string
    {
        $at = strpos($text, $old);
        Assert::assertIsInt($at);

        return substr_replace($text, $new, $at, strlen($old));
    }

    /**
     * The body of a reply, with its documents.
     *
     * @param Json $recipe
     */
    public static function bodyOf(array $recipe): string
    {
        $documents = '';
        foreach (self::object($recipe['documents'] ?? []) as $document) {
            $document = self::object($document);
            $names = '';
            foreach (['NSU' => array_key_exists('nsu', $document) ? $document['nsu'] : '000000000000007', 'schema' => array_key_exists('schema', $document) ? $document['schema'] : 'x_v1.01.xsd'] as $name => $value) {
                $names .= $value === null ? '' : " {$name}=\"" . self::text($value) . '"';
            }
            $content = $document['content'] ?? base64_encode((string) gzencode(self::textOf($document)));
            $documents .= "<docZip{$names}>" . self::text($content) . '</docZip>';
        }

        return str_replace('{documents}', $documents, self::textOf($recipe));
    }

    /**
     * What a call must give, with the text of each document in the place of `sent`.
     *
     * @param Json $recipe
     */
    public static function returnsOf(mixed $expected, array $recipe): mixed
    {
        if (!is_array($expected)) {
            return $expected;
        }
        $read = static fn(mixed $document, int $i): array => (self::object($document)['xml'] ?? null) === 'sent'
            ? ['xml' => self::textOf(self::object(self::object($recipe['documents'])[$i] ?? null))] + self::object($document)
            : self::object($document);
        if (!isset($expected['documents'])) {
            return $read($expected, 0);
        }
        $documents = array_values(self::object($expected['documents']));

        return ['documents' => array_map($read, $documents, array_keys($documents))] + $expected;
    }

    /**
     * The error of a call, after a check that it has no cause and that nothing secret is in it or in the arguments of the
     * package's calls in its stack trace (receivedInvoice.R10).
     *
     * @param \Closure(): mixed $run
     */
    public static function failure(\Closure $run): BrasilInterfaceApiException
    {
        $before = ini_set('zend.exception_ignore_args', '0');
        try {
            $run();
        } catch (BrasilInterfaceApiException $e) {
            Assert::assertNull($e->getPrevious());
            $args = [];
            foreach ($e->getTrace() as $frame) {
                $class = $frame['class'] ?? '';
                if (str_starts_with($class, 'BrasilInterface\Apis\\') && !str_contains($class, '\Tests\\')) {
                    $args[] = $frame['args'] ?? Assert::fail('the trace has no arguments');
                }
            }
            Assert::assertNotSame([], $args);
            self::assertHidden($e . $e->getMessage() . var_export($args, true));

            return $e;
        } finally {
            ini_set('zend.exception_ignore_args', (string) $before);
        }
        Assert::fail('no error was raised');
    }

    /** Checks that a text has no secret of the cases, and no line of a key or of the company's certificate. */
    public static function assertHidden(string $shown): void
    {
        $lines = array_map(static fn(string $name): string => explode("\n", self::pem($name))[1], ['company', 'companyKey', 'damagedKey', 'strangerKey', 'weakKey', 'rsaKey', 'companyKeyEncrypted']);
        foreach ([...self::object(self::all()['secrets']), ...$lines] as $secret) {
            Assert::assertStringNotContainsString(self::text($secret), $shown);
        }
    }

    /**
     * Compares an error with the one of a case. An error with no rule there may have any.
     *
     * @param Json $expected
     */
    public static function assertError(array $expected, BrasilInterfaceApiException $e): void
    {
        $wanted = $expected + ['rule' => $e->rule, 'field' => null, 'retryAfter' => null, 'says' => [], 'saysNot' => []];
        Assert::assertSame([$wanted['kind'], $wanted['rule'], $wanted['field'], $wanted['retryAfter']], [$e->kind->value, $e->rule, $e->field, $e->retryAfter]);
        foreach (self::object($wanted['says']) as $text) {
            Assert::assertStringContainsString(self::text($text), $e->getMessage());
        }
        foreach (self::object($wanted['saysNot']) as $text) {
            Assert::assertStringNotContainsString(self::text($text), $e->getMessage());
        }
    }

    /** The error of a request that got no answer. */
    public static function assertUnanswered(ApiErrorKind $kind, BrasilInterfaceApiException $e): void
    {
        self::assertError(['kind' => $kind->value, 'rule' => 'C-ERR-2'], $e);
    }
}
