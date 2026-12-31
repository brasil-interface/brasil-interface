<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** The main fields of a received invoice, as sent (receivedInvoice.R9). */
final readonly class ReceivedInvoiceSummary
{
    /** @param 'authorized'|'denied'|'cancelled'|null $status null when the document does not say one of the three */
    public function __construct(
        public string $issuerTaxId,
        public string $issuerName,
        public string $issuedAt,
        public string $total,
        public ?string $status,
    ) {}
}
