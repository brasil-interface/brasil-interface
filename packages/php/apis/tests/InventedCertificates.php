<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

/** Certificates made in each run. Every name and key is invented. */
final class InventedCertificates
{
    private const CONFIG = <<<'CNF'
        [req]
        distinguished_name = name
        [name]
        [ca]
        basicConstraints = critical, CA:TRUE
        [client]
        basicConstraints = critical, CA:FALSE
        [server]
        basicConstraints = critical, CA:FALSE
        subjectAltName = IP:%s
        CNF;

    /**
     * A certificate and its key in PEM, signed by an issuer, or by itself.
     *
     * @param array{string, string}|null $issuer
     * @param ?int                       $rsaBits null for a P-256 key, or an Ed25519 one
     * @return array{string, string}
     */
    public static function issue(string $name, ?array $issuer = null, ?string $host = null, ?int $rsaBits = null, bool $ed25519 = false): array
    {
        $config = (string) tempnam(sys_get_temp_dir(), 'bi-cnf');
        file_put_contents($config, sprintf(self::CONFIG, $host ?? '127.0.0.1'));
        $kind = str_ends_with($name, 'CA') ? 'ca' : ($host === null ? 'client' : 'server');
        $options = ['config' => $config, 'digest_alg' => $ed25519 ? 'null' : 'sha256', 'x509_extensions' => $kind];
        try {
            $key = openssl_pkey_new(['config' => $config] + match (true) {
                $ed25519 => ['private_key_type' => OPENSSL_KEYTYPE_ED25519],
                $rsaBits === null => ['private_key_type' => OPENSSL_KEYTYPE_EC, 'curve_name' => 'prime256v1'],
                default => ['private_key_type' => OPENSSL_KEYTYPE_RSA, 'private_key_bits' => $rsaBits],
            });
            if ($key === false) {
                throw new \RuntimeException('no key');
            }
            $signer = $issuer[1] ?? $key;
            $own = $key;
            $request = openssl_csr_new(['commonName' => $name], $own, $options);
            $certificate = $request instanceof \OpenSSLCertificateSigningRequest
                ? openssl_csr_sign($request, $issuer[0] ?? null, $signer, 1, $options, random_int(1, PHP_INT_MAX))
                : false;
            if ($certificate === false) {
                throw new \RuntimeException('no certificate');
            }
            openssl_x509_export($certificate, $pem);

            return [is_string($pem) ? $pem : throw new \RuntimeException('no certificate'), self::keyPem($key, $config)];
        } finally {
            unlink($config);
        }
    }

    /** The key with a password, which may be empty. */
    public static function encrypted(string $keyPem, string $password = 'invented'): string
    {
        $config = (string) tempnam(sys_get_temp_dir(), 'bi-cnf');
        file_put_contents($config, sprintf(self::CONFIG, '127.0.0.1'));
        $key = openssl_pkey_get_private($keyPem);
        try {
            return $key === false ? throw new \RuntimeException('no key') : self::keyPem($key, $config, $password);
        } finally {
            unlink($config);
        }
    }

    private static function keyPem(\OpenSSLAsymmetricKey $key, string $config, ?string $password = null): string
    {
        openssl_pkey_export($key, $pem, $password, ['config' => $config]);

        return is_string($pem) ? $pem : throw new \RuntimeException('no key');
    }

    private static function derOf(string $pem): string
    {
        return (string) base64_decode((string) preg_replace('/-----[^-]+-----|\s/', '', $pem), true);
    }

    /** The P-256 key with the last bit of its private value changed, and its public value as it was. */
    public static function damagedKey(string $pem): string
    {
        $der = self::derOf($pem);
        $last = (int) strpos($der, "\x04\x20") + 33;
        $der[$last] = $der[$last] ^ "\x01";

        return self::pemOf('PRIVATE KEY', $der);
    }

    /** The certificate, or key, with some bytes of its DER, in hex, changed: the first $old at or after $start. */
    public static function damaged(string $pem, string $old, string $new, int $start = 0, string $label = 'CERTIFICATE'): string
    {
        $der = self::derOf($pem);
        $at = strpos($der, (string) hex2bin($old), $start);
        if ($at === false) {
            throw new \RuntimeException('not there');
        }

        return self::pemOf($label, substr_replace($der, (string) hex2bin($new), $at, intdiv(strlen($old), 2)));
    }

    /** The PEM of a DER. */
    private static function pemOf(string $label, string $der): string
    {
        return "-----BEGIN {$label}-----\n" . chunk_split(base64_encode($der), 64, "\n") . "-----END {$label}-----\n";
    }
}
