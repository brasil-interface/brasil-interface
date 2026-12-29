<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Identification and basic details of a legislative matter (senado.R7). */
final readonly class Matter
{
    public function __construct(
        public string $code,
        public string $identification,
        public string $subtype,
        public string $subtypeDescription,
        public string $number,
        public string $year,
        public bool $inProgress,
        public ?string $summary,
        public ?string $author,
        /** ISO date YYYY-MM-DD, or null. */
        public ?string $presentedOn,
    ) {}
}
