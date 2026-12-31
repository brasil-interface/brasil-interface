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
     * @param ?int                       $rsaBits null for a P-256 key
     * @return array{string, string}
     */
    public static function issue(string $name, ?array $issuer = null, ?string $host = null, ?int $rsaBits = null): array
    {
        $config = (string) tempnam(sys_get_temp_dir(), 'bi-cnf');
        file_put_contents($config, sprintf(self::CONFIG, $host ?? '127.0.0.1'));
        $kind = str_ends_with($name, 'CA') ? 'ca' : ($host === null ? 'client' : 'server');
        $options = ['config' => $config, 'digest_alg' => 'sha256', 'x509_extensions' => $kind];
        try {
            $key = openssl_pkey_new(['config' => $config] + ($rsaBits === null
                ? ['private_key_type' => OPENSSL_KEYTYPE_EC, 'curve_name' => 'prime256v1']
                : ['private_key_type' => OPENSSL_KEYTYPE_RSA, 'private_key_bits' => $rsaBits]));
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

    /** The key with a password. */
    public static function encrypted(string $keyPem): string
    {
        $config = (string) tempnam(sys_get_temp_dir(), 'bi-cnf');
        file_put_contents($config, sprintf(self::CONFIG, '127.0.0.1'));
        $key = openssl_pkey_get_private($keyPem);
        try {
            return $key === false ? throw new \RuntimeException('no key') : self::keyPem($key, $config, 'invented');
        } finally {
            unlink($config);
        }
    }

    private static function keyPem(\OpenSSLAsymmetricKey $key, string $config, ?string $password = null): string
    {
        openssl_pkey_export($key, $pem, $password, ['config' => $config]);

        return is_string($pem) ? $pem : throw new \RuntimeException('no key');
    }

    /** The certificate with some bytes of its DER, in hex, changed: the first $old at or after $start. */
    public static function damaged(string $pem, string $old, string $new, int $start = 0): string
    {
        $der = (string) base64_decode((string) preg_replace('/-----[^-]+-----|\s/', '', $pem), true);
        $at = strpos($der, (string) hex2bin($old), $start);
        if ($at === false) {
            throw new \RuntimeException('not there');
        }

        return self::certificateOf(substr_replace($der, (string) hex2bin($new), $at, intdiv(strlen($old), 2)));
    }

    /** The PEM of a DER. */
    public static function certificateOf(string $der): string
    {
        return "-----BEGIN CERTIFICATE-----\n" . chunk_split(base64_encode($der), 64, "\n") . "-----END CERTIFICATE-----\n";
    }
}
