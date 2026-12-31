<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One classification dimension returned on a SIDRA data row (ibgeSidra.R4). */
final readonly class SidraCategory
{
    public function __construct(
        public string $classification,
        public string $code,
        public string $name,
    ) {}
}
