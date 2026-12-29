<?php

declare(strict_types=1);

namespace BrasilInterface;

/** A recurrence that changed, from PixAutomatic::getRecurrences(). */
final readonly class RecurrenceNotice
{
    public function __construct(
        public string $recurrenceId,
        /** `CRIADA`, `APROVADA`, `REJEITADA`, `EXPIRADA`, `CANCELADA`, or a status the API adds later. */
        public string $status,
        /** The code of the rejection or cancellation, if any. */
        public ?string $reasonCode,
        public ?string $reason,
    ) {}
}
