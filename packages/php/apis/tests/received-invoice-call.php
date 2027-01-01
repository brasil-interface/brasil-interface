<?php

declare(strict_types=1);

// One listSince in a process of its own, for what PHP reads only when it starts:
// `php received-invoice-call.php <certificates> <key> <root> <address>`. It prints the lastNsu, or the kind of the error.

use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\ReceivedInvoice;
use BrasilInterface\Apis\ReceivedInvoiceListSinceRequest;

require dirname(__DIR__, 2) . '/vendor/autoload.php';

[, $certificates, $key, $root, $address] = $argv + ['', '', '', '', ''];
try {
    echo ReceivedInvoice::listSince(new ReceivedInvoiceListSinceRequest($certificates, $key, '12ABC34501DE35'), $address, $root)->lastNsu;
} catch (BrasilInterfaceApiException $e) {
    echo $e->kind->value;
}
