<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One resource inside a Dataset (bndes.R5). */
final readonly class DatasetResource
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
