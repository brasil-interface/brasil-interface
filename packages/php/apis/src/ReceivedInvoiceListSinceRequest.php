<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** What ReceivedInvoice::listSince needs. The other fields are in ReceivedInvoiceRequest. */
final readonly class ReceivedInvoiceListSinceRequest extends ReceivedInvoiceRequest
{
    /** @param ?string $afterNsu the `lastNsu` of the page before; null is `0`, the start */
    public function __construct(
        #[\SensitiveParameter]
        string $certificatePem,
        #[\SensitiveParameter]
        string $privateKeyPem,
        #[\SensitiveParameter]
        string $taxId,
        public ?string $afterNsu = null,
        ?string $environment = null,
        ?string $stateCode = null,
    ) {
        parent::__construct($certificatePem, $privateKeyPem, $taxId, $environment, $stateCode);
    }
}
