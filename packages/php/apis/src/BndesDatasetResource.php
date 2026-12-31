<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One resource inside a BndesDataset (bndes.R5). */
final readonly class BndesDatasetResource
{
    public function __construct(
        public string $id,
        public string $name,
        public string $format,
        public ?string $resourceLink,
        public ?string $description,
        public ?int $size,
        public ?string $lastModified,
    ) {}
}
