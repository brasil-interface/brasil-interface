<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One classification filter passed in SidraQuery::$classifications (ibgeSidra.R1, R2). */
final readonly class SidraClassificationFilter
{
    public function __construct(
        public string $id,
        public string $categories,
    ) {}
}
