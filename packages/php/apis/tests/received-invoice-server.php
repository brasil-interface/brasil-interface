<?php

declare(strict_types=1);

// A tax authority on 127.0.0.1 for ReceivedInvoiceServer: `php received-invoice-server.php <folder> <new|old>`. It takes only certificates of
// root.pem, writes each request to requests.log, and answers as reply.json and reply.body say.

$folder = $argv[1] ?? '';
// TLS 1.1 is under the lowest security level that OpenSSL has by itself.
$old = ($argv[2] ?? '') === 'old';
$tls = stream_context_create(['ssl' => [
    'local_cert' => "{$folder}/own.pem",
    'cafile' => "{$folder}/root.pem",
    'verify_peer' => true,
    'verify_peer_name' => false,
    'capture_peer_cert' => true,
    // It speaks only HTTP/1.1: a client that offers HTTP/2 gets no answer it can read.
    'alpn_protocols' => 'h2,http/1.1',
    'crypto_method' => $old ? STREAM_CRYPTO_METHOD_TLSv1_1_SERVER : STREAM_CRYPTO_METHOD_TLSv1_2_SERVER | STREAM_CRYPTO_METHOD_TLSv1_3_SERVER,
] + ($old ? ['security_level' => 0, 'ciphers' => 'ALL:@SECLEVEL=0'] : [])]);
$server = stream_socket_server('tcp://127.0.0.1:0', $code, $message, STREAM_SERVER_BIND | STREAM_SERVER_LISTEN, $tls);
if ($server === false) {
    exit(1);
}
file_put_contents("{$folder}/address.new", stream_socket_get_name($server, false));
rename("{$folder}/address.new", "{$folder}/address");

for (;;) {
    $client = @stream_socket_accept($server, 3600);
    if ($client === false || @stream_socket_enable_crypto($client, true) !== true) {
        continue;
    }
    $head = '';
    while (($line = fgets($client)) !== false && $line !== "\r\n") {
        $head .= $line;
    }
    if ($head === '') {
        continue;
    }
    [$method, $path] = explode(' ', $head);
    preg_match_all('/^([^:\r\n]+): *(.*)\r$/m', $head, $lines);
    $headers = array_combine(array_map(strtolower(...), $lines[1]), $lines[2]);
    $length = (int) ($headers['content-length'] ?? '0');
    $body = $length > 0 ? stream_get_contents($client, $length) : '';
    $ssl = stream_context_get_options($client)['ssl'] ?? [];
    $peer = is_array($ssl) && ($ssl['peer_certificate'] ?? null) instanceof OpenSSLCertificate ? openssl_x509_parse($ssl['peer_certificate']) : false;
    $subject = $peer === false ? [] : $peer['subject'];
    file_put_contents(
        "{$folder}/requests.log",
        json_encode(['method' => $method, 'path' => $path, 'headers' => $headers, 'body' => $body, 'client' => is_array($subject) ? $subject['CN'] ?? null : null], JSON_THROW_ON_ERROR) . "\n",
        FILE_APPEND,
    );
    $reply = json_decode((string) file_get_contents("{$folder}/reply.json"), true);
    $mode = is_array($reply) ? $reply['mode'] ?? null : null;
    $head = is_array($reply) && is_string($reply['head'] ?? null) ? $reply['head'] : '';
    $content = (string) file_get_contents("{$folder}/reply.body");
    if ($mode === 'reply') {
        @fwrite($client, $head . $content);
    } elseif ($mode === 'silent') {
        // Until the client leaves.
        @fread($client, 1);
    } elseif ($mode === 'drip') {
        for (@fwrite($client, $head); @fwrite($client, ' ') === 1;) {
            usleep(50000);
        }
    } elseif ($mode === 'endless') {
        $piece = "100000\r\n" . str_repeat(' ', 0x100000) . "\r\n";
        @fwrite($client, $head);
        $sent = 0;
        while ($sent < 64 && @fwrite($client, $piece) === strlen($piece)) {
            $sent++;
        }
        file_put_contents("{$folder}/sent", (string) $sent);
    }
    @fclose($client);
}
