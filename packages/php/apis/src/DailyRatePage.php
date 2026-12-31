<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One page of up to 100 daily interest rates (bcbRates.R10). */
final readonly class DailyRatePage
{
    /** @param list<DailyRate> $items */
    public function __construct(
        public array $items,
        public bool $hasMore,
    ) {}
}
