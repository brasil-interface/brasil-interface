<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Internal;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;

/** The company's certificate and key, and the curl options that show them to the server (receivedInvoice.R1, R2, R10). */
final class ClientCertificate
{
    private const RULE = 'receivedInvoice.R2';
    /** A block of PEM, from its BEGIN to its own END, with no other BEGIN between them. */
    private const BLOCK = '/-----BEGIN ([A-Z0-9 ]+)-----[^-]*+(?:-(?!----BEGIN |----END \1-----)[^-]*+)*+-----END \1-----/';
    /** libcurl 7.77.0, the first that takes the roots from memory. */
    private const CURL = 0x074D00;

    /**
     * The certificates in PEM, in their order and with no text around them, or invalid_argument.
     *
     * @return non-empty-list<string>
     */
    public static function certificatesOf(string $fn, string $field, string $rule, #[\SensitiveParameter] string $pem): array
    {
        $found = [];
        foreach (self::blocksOf($pem, 'CERTIFICATE') as $block) {
            // A block with headers is encrypted, and OpenSSL would ask for its password on the terminal.
            $certificate = \str_contains($block, ':') ? false : @\openssl_x509_read($block);
            // OpenSSL reads the public key only when asked.
            if ($certificate === false || @\openssl_pkey_get_public($certificate) === false) {
                $found = [];
                break;
            }
            $found[] = $block;
        }

        return $found === [] ? throw BrasilInterfaceApiException::badArgument($fn, $field, $rule, "{$field} must be certificates in PEM") : $found;
    }

    /** The block of the key, or invalid_argument for one that is encrypted or cannot be read. */
    public static function keyOf(string $fn, #[\SensitiveParameter] string $pem): string
    {
        $block = self::blocksOf($pem, 'PRIVATE KEY')[0] ?? '';

        // It gets a block and never the text of the caller: OpenSSL in PHP opens a text such as `file:///etc/key.pem`.
        return @\openssl_pkey_get_private($block) === false
            ? throw BrasilInterfaceApiException::badArgument($fn, 'privateKeyPem', self::RULE, 'privateKeyPem must be a key in PEM, not encrypted')
            : $block;
    }

    /**
     * The blocks whose label ends so, or none when a block does not end.
     *
     * @return list<string>
     */
    private static function blocksOf(#[\SensitiveParameter] string $pem, string $label): array
    {
        if (\str_contains((string) \preg_replace(self::BLOCK, ' ', $pem), '-----BEGIN ')) {
            return [];
        }
        \preg_match_all(self::BLOCK, $pem, $blocks, \PREG_SET_ORDER);

        return \array_column(\array_filter($blocks, static fn(#[\SensitiveParameter] array $block): bool => \str_ends_with($block[1], $label)), 0);
    }

    /**
     * The curl options of the TLS of the company. The key goes from memory to curl. The server is always checked, against
     * $roots alone or what curl trusts.
     *
     * @param non-empty-list<string>  $certificates the one of the company first
     * @param ?non-empty-list<string> $roots
     * @return array<int, mixed>
     */
    public static function curlOptions(string $fn, #[\SensitiveParameter] array $certificates, #[\SensitiveParameter] string $key, ?array $roots): array
    {
        if (!\openssl_x509_check_private_key($certificates[0], $key)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'privateKeyPem', self::RULE, 'privateKeyPem is not the key of certificatePem');
        }
        self::requireMemory($fn, \curl_version(), \getenv('SSLKEYLOGFILE'));

        return [
            CURLOPT_SSLCERT_BLOB => \implode("\n", $certificates),
            CURLOPT_SSLKEY_BLOB => $key,
            CURLOPT_SSL_VERIFYPEER => true,
            CURLOPT_SSL_VERIFYHOST => 2,
            CURLOPT_SSLVERSION => CURL_SSLVERSION_TLSv1_2,
            // HTTP/2 forbids a server to ask for the certificate after the request.
            CURLOPT_HTTP_VERSION => CURL_HTTP_VERSION_1_1,
            // An empty text also turns off the proxy variables.
            CURLOPT_PROXY => '',
        ] + ($roots === null ? [] : [CURLOPT_CAINFO_BLOB => \implode("\n", $roots), CURLOPT_CAPATH => '/dev/null']);
    }

    /**
     * Refuses a curl that takes a certificate only from a file, or that would write the secrets of the TLS to one
     * (receivedInvoice.R10).
     *
     * @param array<mixed>|false $curl   what curl_version() gives
     * @param string|false               $keyLog the variable SSLKEYLOGFILE: curl reads it when PHP starts, and nothing here can stop it
     */
    public static function requireMemory(string $fn, array|false $curl, string|false $keyLog): void
    {
        if ($keyLog !== false && $keyLog !== '') {
            throw new BrasilInterfaceApiException(ApiErrorKind::Network, $fn, "{$fn}: unset SSLKEYLOGFILE, or curl writes the secrets of the TLS to it", rule: 'C-ERR-2');
        }
        $version = $curl['version_number'] ?? 0;
        $tls = $curl['ssl_version'] ?? '';
        // PHP has the constant when it was built with such a curl. GnuTLS ignores a certificate from memory.
        if ([\defined('CURLOPT_CAINFO_BLOB'), $version >= self::CURL, \is_string($tls) && !\str_contains($tls, 'GnuTLS')] !== [true, true, true]) {
            throw new BrasilInterfaceApiException(ApiErrorKind::Network, $fn, "{$fn}: ext-curl needs libcurl 7.77 or later with OpenSSL, to take a certificate from memory", rule: 'C-ERR-2');
        }
    }
}
