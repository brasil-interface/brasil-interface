<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Input record for SICONFI `/dca` (siconfi.R6, siconfi.R7). */
final readonly class DcaQuery
{
    public function __construct(
        public int $year,
        public int $entityCode,
        public ?string $annex = null,
    ) {}
}
