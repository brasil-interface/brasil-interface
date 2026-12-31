<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One public ANEEL dataset summary (aneel.R6). */
final readonly class AneelDatasetSummary
{
    public function __construct(
        public string $id,
        public string $name,
        public string $title,
        public ?string $notes,
        public ?string $organization,
        public int $resourceCount,
        public ?string $modifiedAt,
        public ?string $licenseTitle,
    ) {}
}
