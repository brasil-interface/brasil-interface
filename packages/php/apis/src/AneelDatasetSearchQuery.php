<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Search input record for Aneel::searchDatasets (aneel.R4). */
final readonly class AneelDatasetSearchQuery
{
    public function __construct(
        public string $query,
        public ?int $page = null,
    ) {}
}
