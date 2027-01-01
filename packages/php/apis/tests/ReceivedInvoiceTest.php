<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\Internal\ClientCertificate;
use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Xml;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

/**
 * receivedInvoice in PHP alone: the wire, the TLS, the way of the key, and what stays hidden. What every language must answer
 * alike is in ReceivedInvoiceCasesTest.
 */
final class ReceivedInvoiceTest extends TestCase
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

    protected function setUp(): void
    {
        self::$server->reply(self::emptyPage());
    }

    private static function emptyPage(): string
    {
        return ReceivedInvoiceCases::textOf(['text' => 'empty']);
    }

    /** @param array<mixed> $options */
    private static function failure(array $options = [], ?string $baseUrl = null): BrasilInterfaceApiException
    {
        return ReceivedInvoiceCases::failure(static fn() => ReceivedInvoiceCases::call([], $baseUrl ?? self::$server->baseUrl, $options));
    }

    // ---- the TLS

    /** A server of another root or host gets no request (receivedInvoice.R1). */
    public function testChecksTheCertificateOfTheServer(): void
    {
        [$another] = InventedCertificates::issue('Another CA');
        ReceivedInvoiceCases::assertUnanswered(ApiErrorKind::Network, self::failure(['serverCaPem' => $another]));
        self::assertSame([], self::$server->requests());

        $server = new ReceivedInvoiceServer(ReceivedInvoiceCases::pem('serverOfAnotherHost'), ReceivedInvoiceCases::pem('root'));
        try {
            $server->reply(self::emptyPage());
            ReceivedInvoiceCases::assertUnanswered(ApiErrorKind::Network, self::failure(baseUrl: $server->baseUrl));
            self::assertSame([], $server->requests());
        } finally {
            $server->stop();
        }
    }

    /**
     * What one call prints in a new process of PHP.
     *
     * @param list<string>          $arguments
     * @param array<string, string> $environment
     */
    private static function inAnotherProcess(string $root, array $arguments = [], array $environment = [], ?string $baseUrl = null): string
    {
        $command = [PHP_BINARY, ...$arguments, __DIR__ . '/received-invoice-call.php', ReceivedInvoiceCases::pem('company') . ReceivedInvoiceCases::pem('middle'), ReceivedInvoiceCases::pem('companyKey'), $root, $baseUrl ?? self::$server->baseUrl];
        $process = proc_open($command, [['file', '/dev/null', 'r'], ['pipe', 'w']], $pipes, null, $environment + getenv());
        self::assertNotFalse($process);
        $printed = (string) stream_get_contents($pipes[1]);
        proc_close($process);

        return $printed;
    }

    /** The roots of the platform do not count for the fake server, and no setting of PHP turns off the check (receivedInvoice.R1). */
    public function testTrustsTheOneRootAlone(): void
    {
        $file = (string) tempnam(sys_get_temp_dir(), 'bi-root');
        file_put_contents($file, ReceivedInvoiceCases::pem('serverRoot'));
        try {
            [$another] = InventedCertificates::issue('Another CA');
            file_put_contents("{$file}.php", "<?php stream_context_set_default(['ssl' => ['verify_peer' => false, 'verify_peer_name' => false, 'allow_self_signed' => true]]);");
            foreach (["curl.cainfo={$file}", "openssl.cafile={$file}", "auto_prepend_file={$file}.php"] as $setting) {
                self::assertSame('network', self::inAnotherProcess($another, ['-d', $setting]), $setting);
            }
            self::assertSame([], self::$server->requests());
        } finally {
            unlink($file);
            @unlink("{$file}.php");
        }
    }

    /** A machine may allow an older TLS, and the call does not (receivedInvoice.R1). */
    public function testTakesNoTlsUnder12(): void
    {
        $settings = (string) tempnam(sys_get_temp_dir(), 'bi-conf');
        file_put_contents($settings, "openssl_conf = a\n[a]\nssl_conf = b\n[b]\nsystem_default = c\n[c]\nMinProtocol = TLSv1\nCipherString = ALL:@SECLEVEL=0\n");
        $old = new ReceivedInvoiceServer(ReceivedInvoiceCases::pem('server'), ReceivedInvoiceCases::pem('root'), old: true);
        $old->reply(self::emptyPage());
        try {
            self::assertSame('network', self::inAnotherProcess(ReceivedInvoiceCases::pem('serverRoot'), environment: ['OPENSSL_CONF' => $settings], baseUrl: $old->baseUrl));
            self::assertSame([], $old->requests());
        } finally {
            $old->stop();
            unlink($settings);
        }
    }

    /** curl opens the file of SSLKEYLOGFILE when PHP starts, so a call would write the secrets of its TLS there (receivedInvoice.R10). */
    public function testWritesNoSecretOfTheTls(): void
    {
        $file = (string) tempnam(sys_get_temp_dir(), 'bi-log');
        try {
            self::assertSame('network', self::inAnotherProcess(ReceivedInvoiceCases::pem('serverRoot'), environment: ['SSLKEYLOGFILE' => $file]));
            // putenv() takes the variable from getenv(), and not from curl.
            file_put_contents("{$file}.php", "<?php putenv('SSLKEYLOGFILE');");
            self::assertSame('network', self::inAnotherProcess(ReceivedInvoiceCases::pem('serverRoot'), ['-d', "auto_prepend_file={$file}.php"], ['SSLKEYLOGFILE' => $file]));
            self::assertSame('', file_get_contents($file));
            self::assertSame([], self::$server->requests());
            self::assertSame('000000000000007', self::inAnotherProcess(ReceivedInvoiceCases::pem('serverRoot'), environment: ['SSLKEYLOGFILE' => '']));
        } finally {
            unlink($file);
            @unlink("{$file}.php");
        }
    }

    /** What the process began with counts, where the system keeps it (receivedInvoice.R10). */
    public function testLooksForTheVariableThatCurlRead(): void
    {
        $logs = [[false, false], ['', ''], [false, "A=1\0SSLKEYLOGFILE=\0B=2"], [false, "XSSLKEYLOGFILE=/invented\0A=SSLKEYLOGFILE=/invented"],
            ['/invented', false], [false, "SSLKEYLOGFILE=/invented\0B=2"], [false, "A=1\0SSLKEYLOGFILE=/invented"]];
        self::assertSame([false, false, false, false, true, true, true], array_map(static fn(array $each): bool => ClientCertificate::logsSecrets(...$each), $logs));
    }

    // ---- the way of the key

    /** @return array<string, array{array<mixed>|false, bool, bool}> */
    public static function curls(): array
    {
        return [
            'OpenSSL' => [['version_number' => 0x074D00, 'ssl_version' => 'OpenSSL/3.0.2'], false, true],
            'SSLKEYLOGFILE' => [['version_number' => 0x074D00, 'ssl_version' => 'OpenSSL/3.0.2'], true, false],
            'too old' => [['version_number' => 0x074CFF, 'ssl_version' => 'OpenSSL/3.0.2'], false, false],
            'GnuTLS' => [['version_number' => 0x080000, 'ssl_version' => 'GnuTLS/3.8.0'], false, false],
            'unknown' => [false, false, false],
        ];
    }

    /**
     * A curl that cannot take the key from memory is an error, and no key goes to a file (receivedInvoice.R10).
     *
     * @param array<mixed>|false $curl
     */
    #[DataProvider('curls')]
    public function testWantsACurlThatTakesTheKeyFromMemory(array|false $curl, bool $logsSecrets, bool $good): void
    {
        if ($good) {
            ClientCertificate::requireMemory('fn', $curl, $logsSecrets);
            self::assertSame([], self::$server->requests());

            return;
        }
        ReceivedInvoiceCases::assertUnanswered(ApiErrorKind::Network, ReceivedInvoiceCases::failure(static fn() => ClientCertificate::requireMemory('fn', $curl, $logsSecrets)));
    }

    /** Nothing is sent without one of the options, as a certificate. */
    public function testAnOptionThatCurlRefusesIsNetwork(): void
    {
        $client = Http::client('fn', self::$server->baseUrl, null, 5, null);
        $company = [ReceivedInvoiceCases::pem('company'), ReceivedInvoiceCases::pem('middle')];
        $tls = ClientCertificate::curlOptions('fn', $company, ReceivedInvoiceCases::pem('companyKey'), [ReceivedInvoiceCases::pem('serverRoot')]);
        Http::send($client, '/', curl: $tls);
        self::assertCount(1, self::$server->requests());
        self::$server->reply('');
        ReceivedInvoiceCases::assertUnanswered(ApiErrorKind::Network, ReceivedInvoiceCases::failure(
            static fn() => Http::send($client, '/', curl: $tls + [CURLOPT_PROTOCOLS_STR => 'invented']),
        ));
        self::assertSame([], self::$server->requests());
    }

    /** OpenSSL in PHP opens a text that begins so. No file is read here (receivedInvoice.R2). */
    public function testTakesNoPath(): void
    {
        $folder = sys_get_temp_dir() . '/bi-pem-' . bin2hex(random_bytes(6));
        mkdir($folder, 0o700);
        try {
            foreach (['certificatePem' => 'company', 'privateKeyPem' => 'companyKey'] as $field => $name) {
                file_put_contents("{$folder}/pem", ReceivedInvoiceCases::pem($name));
                $error = ReceivedInvoiceCases::failure(static fn() => ReceivedInvoiceCases::call(['request' => [$field => "file://{$folder}/pem"]], self::$server->baseUrl));
                ReceivedInvoiceCases::assertError(['kind' => 'invalid_argument', 'rule' => 'receivedInvoice.R2', 'field' => $field], $error);
            }
        } finally {
            unlink("{$folder}/pem");
            rmdir($folder);
        }
        self::assertSame([], self::$server->requests());
    }

    /** OpenSSL reads the public key of a certificate only when asked. */
    public function testRefusesACertificateWithADamagedKey(): void
    {
        // The point of the key is not on the curve: its first byte says 04, and 09 is no form of a point.
        $damaged = InventedCertificates::damaged(ReceivedInvoiceCases::pem('company'), '03420004', '03420009');
        $error = ReceivedInvoiceCases::failure(static fn() => ReceivedInvoiceCases::call(['request' => ['certificatePem' => $damaged]], self::$server->baseUrl));
        ReceivedInvoiceCases::assertError(['kind' => 'invalid_argument', 'rule' => 'receivedInvoice.R2', 'field' => 'certificatePem'], $error);
        self::assertSame([], self::$server->requests());
    }

    /** A key of Ed25519 signs with no digest of its own (receivedInvoice.R2). */
    public function testTakesAnotherKindOfKey(): void
    {
        [$certificate, $key] = InventedCertificates::issue('INVENTADA', ed25519: true);
        self::assertSame($key, ClientCertificate::curlOptions('fn', [$certificate], $key, null)[CURLOPT_SSLKEY_BLOB]);
    }

    /** OpenSSL would ask for its password on the terminal. */
    public function testRefusesAnEncryptedCertificate(): void
    {
        $header = "-----BEGIN CERTIFICATE-----\nProc-Type: 4,ENCRYPTED\nDEK-Info: AES-256-CBC,00112233445566778899AABBCCDDEEFF\n\n";
        $locked = str_replace("-----BEGIN CERTIFICATE-----\n", $header, ReceivedInvoiceCases::pem('company'));
        $error = ReceivedInvoiceCases::failure(static fn() => ReceivedInvoiceCases::call(['request' => ['certificatePem' => $locked]], self::$server->baseUrl));
        ReceivedInvoiceCases::assertError(['kind' => 'invalid_argument', 'rule' => 'receivedInvoice.R2', 'field' => 'certificatePem'], $error);
    }

    /** An empty password is still one (receivedInvoice.R2). */
    public function testRefusesAKeyWithAnEmptyPassword(): void
    {
        $locked = InventedCertificates::encrypted(ReceivedInvoiceCases::pem('companyKey'), '');
        self::assertStringContainsString('ENCRYPTED', $locked);
        // The second one has the label of a key that is not encrypted.
        foreach ([$locked, str_replace('ENCRYPTED ', '', $locked)] as $pem) {
            $error = ReceivedInvoiceCases::failure(static fn() => ReceivedInvoiceCases::call(['request' => ['privateKeyPem' => $pem]], self::$server->baseUrl));
            ReceivedInvoiceCases::assertError(['kind' => 'invalid_argument', 'rule' => 'receivedInvoice.R2', 'field' => 'privateKeyPem'], $error);
        }
    }

    // ---- the wire

    /** Nothing is retried (receivedInvoice.R4). */
    public function testAClosedConnectionIsNetworkWithOneRequest(): void
    {
        self::$server->serve('close');
        ReceivedInvoiceCases::assertUnanswered(ApiErrorKind::Network, self::failure());
        self::assertCount(1, self::$server->requests());
    }

    /** What came of the reply is not in the error (receivedInvoice.R10). */
    public function testAReplyCutShortIsNetwork(): void
    {
        self::$server->serve('reply', "HTTP/1.1 200 OK\r\ncontent-length: 99999\r\n\r\n", self::emptyPage());
        ReceivedInvoiceCases::assertUnanswered(ApiErrorKind::Network, self::failure());
    }

    public function testAReplyThatIsNotUtf8IsUpstream(): void
    {
        self::$server->reply(str_replace('motive', "motive \xff", self::emptyPage()));
        ReceivedInvoiceCases::assertUnanswered(ApiErrorKind::Upstream, self::failure());
    }

    /** A reply with no end is read up to 16 MiB, not to its end or the time limit (receivedInvoice.R4). */
    public function testStopsReadingAtTheLimit(): void
    {
        self::$server->serve('endless', "HTTP/1.1 200 OK\r\ntransfer-encoding: chunked\r\n\r\n");
        ReceivedInvoiceCases::assertUnanswered(ApiErrorKind::Upstream, self::failure());
        self::assertLessThan(32, self::$server->sent());
    }

    /** A server that says nothing, or a byte now and then, is a timeout, with one request (receivedInvoice.R4). */
    public function testTheTimeLimitIsForTheWholeReply(): void
    {
        foreach (['silent', 'drip'] as $mode) {
            self::$server->serve($mode, "HTTP/1.1 200 OK\r\ncontent-length: 1000\r\n\r\n");
            $start = microtime(true);
            ReceivedInvoiceCases::assertUnanswered(ApiErrorKind::Timeout, self::failure(['timeout' => 0.5]));
            self::assertLessThan(5, microtime(true) - $start);
            self::assertCount(1, self::$server->requests());
        }
    }

    /** The connection goes straight to the address (receivedInvoice.R1). */
    public function testSendsTheUserAgentAndTakesNoProxy(): void
    {
        $names = ['HTTPS_PROXY', 'https_proxy', 'ALL_PROXY', 'all_proxy'];
        foreach ($names as $name) {
            putenv("{$name}=http://127.0.0.1:9");
        }
        try {
            ReceivedInvoiceCases::call([], self::$server->baseUrl, ['userAgent' => 'invented']);
        } finally {
            foreach ($names as $name) {
                putenv($name);
            }
        }
        [$request] = self::$server->requests();
        $headers = ReceivedInvoiceCases::object($request['headers']);
        self::assertSame(['invented', 'text/xml'], [$headers['user-agent'], $headers['accept']]);
    }

    // ---- the documents

    /** libxml has a limit of 10 million bytes for one text, and one bad document must not stop the others (receivedInvoice.R8). */
    public function testReadsAReplyWithALongDocument(): void
    {
        $long = ['text' => '', 'content' => str_repeat('QUJD', 3000000)];
        self::$server->reply(ReceivedInvoiceCases::bodyOf(['text' => 'page', 'documents' => [$long, ['text' => 'event']]]));
        $page = json_decode(json_encode(ReceivedInvoiceCases::call([], self::$server->baseUrl), JSON_THROW_ON_ERROR), true);
        self::assertSame(['unreadable', 'event'], array_column(ReceivedInvoiceCases::object(ReceivedInvoiceCases::object($page)['documents']), 'type'));
    }

    /** No more than the limit is ever in memory (receivedInvoice.R4). */
    public function testStopsAGzipBomb(): void
    {
        $gzip = deflate_init(ZLIB_ENCODING_GZIP);
        self::assertNotFalse($gzip);
        $bomb = '';
        for ($i = 0; $i < 256; $i++) {
            $bomb .= deflate_add($gzip, str_repeat('a', Http::MEBIBYTE), ZLIB_NO_FLUSH);
        }
        $bomb .= deflate_add($gzip, '', ZLIB_FINISH);
        self::$server->reply(ReceivedInvoiceCases::bodyOf(['text' => 'page', 'documents' => [['text' => '', 'content' => base64_encode($bomb)]]]));
        memory_reset_peak_usage();
        $before = memory_get_usage();
        ReceivedInvoiceCases::call([], self::$server->baseUrl);
        self::assertLessThan(32 * Http::MEBIBYTE, memory_get_peak_usage() - $before);
    }

    /** Each entity is two of the one before: read, they would be a thousand million (receivedInvoice.R5). */
    public function testStopsAtADoctypeBeforeItsEntities(): void
    {
        $dtd = '<!ENTITY % a0 "">';
        for ($i = 1; $i <= 30; $i++) {
            $of = '&#37;a' . ($i - 1) . ';';
            $dtd .= "<!ENTITY % a{$i} \"{$of}{$of}\">";
        }
        $start = microtime(true);
        self::assertNull(Xml::rootOf("<!DOCTYPE a [{$dtd}%a30;]><a/>"));
        // Longer than the limit for a comment of the first look, and not of the second.
        self::assertNull(Xml::rootOf('<!--' . str_repeat('x', 11000000) . '--><!DOCTYPE a><a/>'));
        self::assertLessThan(5, microtime(true) - $start);
    }

    /** The limits are counted before the parser, in little time and with no copy (receivedInvoice.R5). */
    public function testRefusesHostileTextInLittleTime(): void
    {
        $times = 1 << 24;
        memory_reset_peak_usage();
        $before = memory_get_usage();
        $start = microtime(true);
        foreach (['<', 'xmlns ', "<a b='c'>", '"', "'"] as $piece) {
            self::assertNull(Xml::rootOf('<a>' . str_repeat($piece, intdiv($times, strlen($piece)))));
        }
        self::assertNull(Xml::rootOf(str_repeat('<' . str_repeat('"', 2000) . str_repeat(' ', 14700), 1000)));
        self::assertLessThan(5, microtime(true) - $start);
        self::assertLessThan(3 * $times, memory_get_peak_usage() - $before);
    }

    /** 50 documents just under the limits, with the memory that PHP has by default (receivedInvoice.R5). */
    public function testReadsAPageOfHostileDocumentsWithTheMemoryOfPhp(): void
    {
        $text = '<resNFe xmlns="http://www.portalfiscal.inf.br/nfe">' . str_repeat('<CPF/>', 149990) . '</resNFe>';
        $document = ['text' => $text, 'padTo' => Http::MEBIBYTE];
        self::$server->reply(ReceivedInvoiceCases::bodyOf(['text' => 'page', 'documents' => array_fill(0, 50, $document)]));
        self::assertSame('000000000000007', self::inAnotherProcess(ReceivedInvoiceCases::pem('serverRoot'), ['-d', 'memory_limit=128M']));
    }

    /** All the children could fill the memory. */
    public function testStopsAtTheChildrenItNeeds(): void
    {
        $root = Xml::rootOf('<a xmlns="u">' . str_repeat('<b/>', 60) . '</a>');
        self::assertNotNull($root);
        self::assertSame([2, 51], [count(Xml::childrenOf($root, 'u', 'b')), count(Xml::childrenOf($root, 'u', 'b', 51))]);
    }

    /** The errors of libxml are of the whole process. */
    public function testLeavesNoErrorOfLibxml(): void
    {
        foreach ([false, true] as $before) {
            $old = libxml_use_internal_errors($before);
            self::assertNull(Xml::rootOf('<a>'));
            self::assertSame([], libxml_get_errors());
            self::assertSame($before, libxml_use_internal_errors($old));
        }
    }

    // ---- the types

    /** The printed form of a request has no key, certificate or taxpayer (receivedInvoice.R10). */
    public function testARequestShowsNothingSecret(): void
    {
        foreach (['listSince' => 'afterNsu', 'getByNsu' => 'nsu', 'getByKey' => 'key'] as $fn => $field) {
            $request = ReceivedInvoiceCases::request($fn, ['environment' => 'test']);
            ob_start();
            var_dump($request);
            $shown = ob_get_clean() . print_r($request, true);
            ReceivedInvoiceCases::assertHidden($shown);
            $json = json_encode([$request], JSON_THROW_ON_ERROR);
            ReceivedInvoiceCases::assertHidden($json);
            self::assertStringContainsString("\"{$field}\":", $json);
            self::assertStringContainsString("[{$field}]", $shown);
            self::assertStringContainsString('[environment] => test', $shown);
        }
    }

    /** A session or a queue would keep the key (receivedInvoice.R10). */
    public function testARequestIsNotSerialized(): void
    {
        $this->expectException(\LogicException::class);
        serialize(ReceivedInvoiceCases::request('listSince'));
    }

    /** A taxId with a typing error is still of a person (receivedInvoice.R10). */
    public function testAnErrorDoesNotShowABadTaxId(): void
    {
        try {
            ReceivedInvoiceCases::call(['request' => ['taxId' => '98765432199']], self::$server->baseUrl);
            self::fail('no error was raised');
        } catch (BrasilInterfaceApiException $e) {
            self::assertStringNotContainsString('98765432199', $e . $e->getMessage());
        }
    }

    /** @return array<string, array{array<mixed>, class-string<\Throwable>}> */
    public static function wrongCalls(): array
    {
        return [
            'an unknown field' => [['request' => ['afterNSU' => '1']], \Error::class],
            'an unknown option' => [['options' => ['verify' => false]], \Error::class],
            'no nsu' => [['fn' => 'getByNsu', 'request' => ['nsu' => null]], \TypeError::class],
        ];
    }

    /**
     * PHP itself refuses these, so a wrong name never reads from 0 (receivedInvoice.R3, C-OPT-1).
     *
     * @param array<mixed>             $case
     * @param class-string<\Throwable> $error
     */
    #[DataProvider('wrongCalls')]
    public function testAWrongCallIsAnErrorOfPhp(array $case, string $error): void
    {
        $this->expectException($error);
        ReceivedInvoiceCases::call($case, self::$server->baseUrl);
    }
}
