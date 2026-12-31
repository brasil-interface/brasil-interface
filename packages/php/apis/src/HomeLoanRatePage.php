<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One page of up to 100 monthly home-loan interest rates (bcbRates.R5). */
final readonly class HomeLoanRatePage
{
    /** @param list<HomeLoanRate> $items */
    public function __construct(
        public array $items,
        public bool $hasMore,
    ) {}
}
