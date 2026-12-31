<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Search parameters for BNDES CKAN datasets (bndes.R1). */
final readonly class DatasetSearchQuery
{
    public function __construct(
        public string $query,
        public ?int $page = null,
    ) {}
}
