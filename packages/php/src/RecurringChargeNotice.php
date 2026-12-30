<?php

declare(strict_types=1);

namespace BrasilInterface;

/** A recurring charge that changed, from PixAutomatic::getCharges(). */
final readonly class RecurringChargeNotice
{
    public function __construct(
        public string $recurrenceId,
        public string $txid,
        /** `CRIADA`, `APROVADA`, `REJEITADA`, `EXPIRADA`, `CANCELADA`, or a status the API adds later. */
        public string $status,
        public ?string $amount,
        /** The code of the rejection or cancellation, if any. */
        public ?string $reasonCode,
        public ?string $reason,
    ) {}
}
