<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Input fields for IbsCbs::calculate() (ibsCbs.R1). */
final readonly class IbsCbsInput
{
    public function __construct(
        public int $baseCents,
        public int $cbsRate,
        public int $ibsUfRate,
        public int $ibsMunRate,
        public int $reductionRate,
    ) {}
}
