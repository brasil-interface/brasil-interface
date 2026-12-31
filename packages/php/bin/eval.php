<?php

// Eval program for conformance (tools/conformance/PROTOCOL.md): one JSON request per stdin line,
// one JSON response per stdout line. The handler is BrasilInterface\Internal\Respond::line.

declare(strict_types=1);

// EVAL_AUTOLOAD is the autoload without the development packages (make conformance-no-dev).
$autoload = getenv('EVAL_AUTOLOAD');
require is_string($autoload) ? $autoload : __DIR__ . '/../vendor/autoload.php';

use BrasilInterface\Internal\Respond;

// A PHP warning or notice would print to stdout and corrupt the protocol: make it a crash instead.
set_error_handler(static function (int $severity, string $message, string $file, int $line): never {
    throw new ErrorException($message, 0, $severity, $file, $line);
});

while (($line = fgets(STDIN)) !== false) {
    if (trim($line) === '') {
        continue;
    }
    echo json_encode(Respond::line($line), JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES), "\n";
}
