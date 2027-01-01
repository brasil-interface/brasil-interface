<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** What ReceivedInvoice::getByKey needs. The other fields are in ReceivedInvoiceRequest. */
final readonly class ReceivedInvoiceGetByKeyRequest extends ReceivedInvoiceRequest
{
    /** @param string $key an NF-e key, of model 55 */
    public function __construct(
        #[\SensitiveParameter]
        string $certificatePem,
        #[\SensitiveParameter]
        string $privateKeyPem,
        #[\SensitiveParameter]
        string $taxId,
        public string $key,
        ?string $environment = null,
        ?string $stateCode = null,
    ) {
        parent::__construct($certificatePem, $privateKeyPem, $taxId, $environment, $stateCode);
    }
}
