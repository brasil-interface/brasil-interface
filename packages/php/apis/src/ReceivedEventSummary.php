<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** The main fields of a received event, as sent (receivedInvoice.R9). */
final readonly class ReceivedEventSummary
{
    public function __construct(
        public string $code,
        public string $sequence,
        public string $description,
        public string $occurredAt,
        public string $protocol,
    ) {}
}
