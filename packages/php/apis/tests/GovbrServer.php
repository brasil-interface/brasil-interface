<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use Firebase\JWT\JWT;

/**
 * A gov.br login server on 127.0.0.1 (`php -S`) that sends the replies a test sets. Every person, client, code and key is
 * invented, and the keys are new in each run.
 */
final class GovbrServer
{
    public const CLIENT = 'test-client.example';
    public const CPF = '00000000191';
    public readonly string $issuer;
    public readonly \OpenSSLAsymmetricKey $key;
    public readonly \OpenSSLAsymmetricKey $other;
    private readonly string $dir;
    /** @var resource */
    private $process;

    public function __construct()
    {
        $this->key = self::newKey(2048);
        $this->other = self::newKey(2048);
        $this->dir = sys_get_temp_dir() . '/bi-govbr-' . bin2hex(random_bytes(6));
        mkdir($this->dir);
        file_put_contents($this->dir . '/router.php', self::ROUTER);
        $probe = stream_socket_server('tcp://127.0.0.1:0');
        if ($probe === false) {
            throw new \RuntimeException('no loopback port');
        }
        $address = (string) stream_socket_get_name($probe, false);
        fclose($probe);
        $this->issuer = "http://{$address}/";
        $quiet = ['file', '/dev/null', 'w'];
        $process = proc_open([PHP_BINARY, '-S', $address, $this->dir . '/router.php'], [['file', '/dev/null', 'r'], $quiet, $quiet], $pipes, $this->dir);
        if ($process === false) {
            throw new \RuntimeException('the loopback server did not start');
        }
        $this->process = $process;
        for ($i = 0; $i < 100; $i++) {
            $conn = @stream_socket_client("tcp://{$address}");
            if ($conn !== false) {
                fclose($conn);

                return;
            }
            usleep(50000);
        }
        throw new \RuntimeException('the loopback server did not start');
    }

    public function stop(): void
    {
        proc_terminate($this->process);
        proc_close($this->process);
        foreach (['router.php', 'token.json', 'jwk.json', 'requests.log'] as $file) {
            @unlink("{$this->dir}/{$file}");
        }
        rmdir($this->dir);
    }

    /** Forgets the requests, and serves a good token and its key. */
    public function reset(): void
    {
        @unlink($this->dir . '/requests.log');
        $this->serveKeys([$this->jwk()]);
        $this->serve($this->signed($this->claims()));
    }

    public function serve(mixed $token): void
    {
        $this->reply('token', 200, json_encode(['access_token' => 'invented', 'id_token' => $token], JSON_THROW_ON_ERROR));
    }

    /** @param list<array<string, mixed>> $keys */
    public function serveKeys(array $keys): void
    {
        $this->reply('jwk', 200, json_encode(['keys' => $keys], JSON_THROW_ON_ERROR));
    }

    /** The next replies of an address, `token` or `jwk`. */
    public function reply(string $address, int $status, string $body): void
    {
        file_put_contents("{$this->dir}/{$address}.json", json_encode([$status, $body], JSON_THROW_ON_ERROR));
    }

    /** @return list<array<mixed>> each request: its first line, its Authorization header and its form */
    public function requests(): array
    {
        $lines = @file($this->dir . '/requests.log', FILE_IGNORE_NEW_LINES);

        return array_map(static fn(string $line): array => (array) json_decode($line, true), $lines === false ? [] : $lines);
    }

    /**
     * Good claims with changes. A change to `[]` takes the claim out.
     *
     * @param array<string, mixed> $change
     * @return array<string, mixed>
     */
    public function claims(array $change = []): array
    {
        $claims = ['iss' => $this->issuer, 'aud' => self::CLIENT, 'sub' => self::CPF, 'nonce' => 'nonce-1', 'exp' => time() + 60];

        return array_filter([...$claims, ...$change], static fn(mixed $value): bool => $value !== []);
    }

    /**
     * A token signed with SHA-256 and RSA, whatever its header says.
     *
     * @param array<string, mixed> $claims
     * @param array<string, mixed> $header
     */
    public function signed(array $claims, array $header = [], ?\OpenSSLAsymmetricKey $key = null): string
    {
        $input = self::unsigned($claims, $header);
        openssl_sign($input, $signature, $key ?? $this->key, OPENSSL_ALGO_SHA256);

        return $input . '.' . JWT::urlsafeB64Encode(is_string($signature) ? $signature : '');
    }

    /**
     * @param array<string, mixed> $claims
     * @param array<string, mixed> $header
     */
    public static function unsigned(array $claims, array $header = []): string
    {
        $parts = [array_filter(['alg' => 'RS256', 'kid' => 'rsa1', ...$header], static fn(mixed $value): bool => $value !== []), $claims];

        return implode('.', array_map(static fn(array $part): string => JWT::urlsafeB64Encode(json_encode($part, JSON_THROW_ON_ERROR)), $parts));
    }

    /**
     * The public key in the form of the jwk reply.
     *
     * @param array<string, mixed> $change
     * @return array<string, mixed>
     */
    public function jwk(?\OpenSSLAsymmetricKey $key = null, array $change = []): array
    {
        $rsa = self::details($key ?? $this->key)['rsa'];
        $jwk = ['kty' => 'RSA', 'kid' => 'rsa1', 'use' => 'sig', 'alg' => 'RS256'];
        foreach (['n', 'e'] as $part) {
            $jwk[$part] = JWT::urlsafeB64Encode(is_array($rsa) && is_string($rsa[$part]) ? $rsa[$part] : '');
        }

        return [...$jwk, ...$change];
    }

    public function publicPem(): string
    {
        $pem = self::details($this->key)['key'];

        return is_string($pem) ? $pem : '';
    }

    public static function newKey(int $bits): \OpenSSLAsymmetricKey
    {
        $key = openssl_pkey_new(['private_key_bits' => $bits, 'private_key_type' => OPENSSL_KEYTYPE_RSA]);

        return $key === false ? throw new \RuntimeException('no key') : $key;
    }

    /** @return array<mixed> */
    private static function details(\OpenSSLAsymmetricKey $key): array
    {
        $details = openssl_pkey_get_details($key);

        return $details === false ? throw new \RuntimeException('no key details') : $details;
    }

    private const ROUTER = <<<'PHP'
        <?php
        $log = [$_SERVER['REQUEST_METHOD'] . ' ' . $_SERVER['REQUEST_URI'], $_SERVER['HTTP_AUTHORIZATION'] ?? null, $_POST];
        file_put_contents(__DIR__ . '/requests.log', json_encode($log) . "\n", FILE_APPEND);
        [$status, $body] = json_decode(file_get_contents(__DIR__ . ($_SERVER['REQUEST_URI'] === '/jwk' ? '/jwk.json' : '/token.json')));
        http_response_code($status);
        if ($status === 307) {
            header('Location: /elsewhere');
        }
        echo $body;
        return true;
        PHP;
}
