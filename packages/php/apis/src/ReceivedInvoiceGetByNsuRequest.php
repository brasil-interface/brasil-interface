<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** What ReceivedInvoice::getByNsu needs. The other fields are in ReceivedInvoiceRequest. */
final readonly class ReceivedInvoiceGetByNsuRequest extends ReceivedInvoiceRequest
{
    /** @param string $nsu 1 to 15 digits */
    public function __construct(
        #[\SensitiveParameter]
        string $certificatePem,
        #[\SensitiveParameter]
        string $privateKeyPem,
        #[\SensitiveParameter]
        string $taxId,
        public string $nsu,
        ?string $environment = null,
        ?string $stateCode = null,
    ) {
        parent::__construct($certificatePem, $privateKeyPem, $taxId, $environment, $stateCode);
    }
}
