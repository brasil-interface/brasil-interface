<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Metadata record of one IPEADATA series (ipeadata.R3). */
final readonly class SeriesMetadata
{
    public function __construct(
        public string $code,
        public ?string $name,
        public ?string $comment,
        public ?string $updatedAt,
        public ?string $base,
        public ?string $sourceAcronym,
        public ?string $sourceName,
        public ?string $sourceUrl,
        public ?string $frequency,
        public ?string $unit,
        public ?string $multiplier,
        public ?string $status,
        public int $themeCode,
        public ?string $countryCode,
        public ?bool $numeric,
    ) {}
}
