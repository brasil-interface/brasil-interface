<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Result of IbsCbs::calculate() (ibsCbs.R3). */
final readonly class IbsCbsResult
{
    public function __construct(
        public int $cbsCents,
        public int $ibsUfCents,
        public int $ibsMunCents,
        public int $ibsTotalCents,
        public int $totalCents,
    ) {}
}
