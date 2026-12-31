<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Input record for TceSp::listRevenues (tceSp.R2, DEC-682). */
final readonly class RevenueQuery
{
    public function __construct(
        public string $municipality,
        public int $year,
        public int $month,
    ) {}
}
