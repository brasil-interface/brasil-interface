<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One dataset summary returned by Bndes::searchDatasets (bndes.R4). */
final readonly class BndesDatasetSummary
{
    public function __construct(
        public string $id,
        public string $name,
        public string $title,
        public ?string $notes,
        public ?string $link,
        public ?string $organization,
        public ?string $modifiedAt,
        public int $resourceCount,
    ) {}
}
