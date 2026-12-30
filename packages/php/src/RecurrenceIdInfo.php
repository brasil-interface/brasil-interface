<?php

declare(strict_types=1);

namespace BrasilInterface;

/** What a recurrence id says, from PixAutomatic::getRecurrenceInfo(). */
final readonly class RecurrenceIdInfo
{
    public function __construct(
        /** Whether a charge can be tried again after its due date. */
        public bool $allowsRetry,
        /** The ISPB of the institution that created it. */
        public string $ispb,
        /** The day it was created, `YYYY-MM-DD`. */
        public string $createdOn,
    ) {}
}
