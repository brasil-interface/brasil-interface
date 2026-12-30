<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Input record for SICONFI `/rgf` (siconfi.R5, siconfi.R7). */
final readonly class RgfQuery
{
    public function __construct(
        public int $year,
        public int $period,
        public int $entityCode,
        public string $power,
        public ?Periodicity $periodicity = null,
        public ?StatementType $statementType = null,
        public ?string $annex = null,
    ) {}
}
