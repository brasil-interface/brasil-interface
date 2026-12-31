<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One page of dataset summaries (aneel.R6). */
final readonly class AneelDatasetPage
{
    /** @param list<AneelDatasetSummary> $items */
    public function __construct(
        public array $items,
        public bool $hasMore,
    ) {}
}
