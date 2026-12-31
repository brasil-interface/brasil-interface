<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Full dataset metadata returned by Bndes::getDataset (bndes.R5). */
final readonly class BndesDataset
{
    /**
     * @param list<string> $tags
     * @param list<BndesDatasetResource> $resources
     */
    public function __construct(
        public string $id,
        public string $name,
        public string $title,
        public ?string $notes,
        public ?string $link,
        public ?string $organization,
        public ?string $licenseTitle,
        public ?string $modifiedAt,
        public array $tags,
        public array $resources,
    ) {}
}
