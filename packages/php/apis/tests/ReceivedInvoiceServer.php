<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

/** An invented tax authority over HTTPS on 127.0.0.1 (received-invoice-server.php), with the reply a test sets. */
final class ReceivedInvoiceServer
{
    public readonly string $baseUrl;
    private readonly string $folder;
    /** @var resource */
    private $process;

    /**
     * @param string $own the certificate of the server and its key, in PEM, both invented in this run
     * @param bool   $old whether it speaks TLS 1.1 alone
     */
    public function __construct(string $own, string $clientRoot, bool $old = false)
    {
        $this->folder = sys_get_temp_dir() . '/bi-received-' . bin2hex(random_bytes(6));
        mkdir($this->folder, 0o700);
        file_put_contents("{$this->folder}/own.pem", $own);
        file_put_contents("{$this->folder}/root.pem", $clientRoot);
        $quiet = ['file', '/dev/null', 'w'];
        $process = proc_open([PHP_BINARY, __DIR__ . '/received-invoice-server.php', $this->folder, $old ? 'old' : 'new'], [['file', '/dev/null', 'r'], $quiet, $quiet], $pipes);
        if ($process === false) {
            throw new \RuntimeException('the loopback server did not start');
        }
        $this->process = $process;
        for ($i = 0; $i < 200 && !is_file("{$this->folder}/address"); $i++) {
            usleep(50000);
        }
        $this->baseUrl = 'https://' . file_get_contents("{$this->folder}/address") . '/';
    }

    public function stop(): void
    {
        proc_terminate($this->process, 9);
        proc_close($this->process);
        foreach (['own.pem', 'root.pem', 'address', 'requests.log', 'reply.json', 'reply.body', 'sent'] as $file) {
            @unlink("{$this->folder}/{$file}");
        }
        rmdir($this->folder);
    }

    /**
     * Forgets the requests, and sets the next replies.
     *
     * @param array<mixed> $headers
     */
    public function reply(string $body, int $status = 200, array $headers = []): void
    {
        $head = "HTTP/1.1 {$status} X\r\nconnection: close\r\ncontent-length: " . strlen($body) . "\r\n";
        foreach ($headers as $name => $value) {
            $head .= "{$name}: " . (is_scalar($value) ? $value : '') . "\r\n";
        }
        $this->serve('reply', $head . "\r\n", $body);
    }

    /** As reply(), with the whole head, and a way to answer: `reply`, `silent`, `drip`, `endless`, or `close` for none. */
    public function serve(string $mode, string $head = '', string $body = ''): void
    {
        @unlink("{$this->folder}/requests.log");
        @unlink("{$this->folder}/sent");
        file_put_contents("{$this->folder}/reply.body", $body);
        file_put_contents("{$this->folder}/reply.json", json_encode(['mode' => $mode, 'head' => $head], JSON_THROW_ON_ERROR));
    }

    /** @return list<array<mixed>> each request: method, path, headers, body, and the name in the certificate of the client */
    public function requests(): array
    {
        $lines = @file("{$this->folder}/requests.log", FILE_IGNORE_NEW_LINES);

        return array_map(static fn(string $line): array => (array) json_decode($line, true), $lines === false ? [] : $lines);
    }

    /** The MiB of an endless reply that left the server. */
    public function sent(): int
    {
        for ($i = 0; $i < 200 && !is_file("{$this->folder}/sent"); $i++) {
            usleep(50000);
        }

        return (int) file_get_contents("{$this->folder}/sent");
    }
}
