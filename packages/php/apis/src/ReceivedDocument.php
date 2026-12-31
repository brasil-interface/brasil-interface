<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One document. Its XML signature is not checked (receivedInvoice.R8, receivedInvoice.R9). */
final readonly class ReceivedDocument
{
    /**
     * @param ?string                                                                    $schema  the schema the service names, e.g. `resNFe_v1.01.xsd`
     * @param 'invoice'|'invoiceSummary'|'event'|'eventSummary'|'other'|'unreadable' $type    `unreadable` is one that could not be read; its NSU still counts
     * @param ?string                                                                    $xml     the text as sent, to store; null for bad base64, gzip or UTF-8, or a text over 1 MiB
     * @param ?string                                                                    $key     the NF-e key, or null when the document has none of the right shape
     * @param ?ReceivedInvoiceSummary                                                    $invoice null when a field of it, `status` apart, is absent, empty or comes twice
     * @param ?ReceivedEventSummary                                                      $event   null when a field of it is absent, empty or comes twice
     */
    public function __construct(
        public ?string $nsu,
        public ?string $schema,
        public string $type,
        public ?string $xml = null,
        public ?string $key = null,
        public ?ReceivedInvoiceSummary $invoice = null,
        public ?ReceivedEventSummary $event = null,
    ) {}
}
