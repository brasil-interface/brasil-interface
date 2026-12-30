<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Input record for SICONFI `/rreo` (siconfi.R4, siconfi.R7). */
final readonly class RreoQuery
{
    public function __construct(
        public int $year,
        public int $period,
        public int $entityCode,
        public ?StatementType $statementType = null,
        public ?string $annex = null,
    ) {}
}
