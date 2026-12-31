<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One page of dataset search results (bndes.R4). */
final readonly class BndesDatasetPage
{
    /** @param list<BndesDatasetSummary> $items */
    public function __construct(
        public array $items,
        public bool $hasMore,
    ) {}
}
