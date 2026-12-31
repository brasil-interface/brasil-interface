<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Query parameters for an IBGE SIDRA aggregate table (ibgeSidra.R1, R2). */
final readonly class SidraQuery
{
    /** @param list<SidraClassificationFilter>|null $classifications */
    public function __construct(
        public string $table,
        public string $territoryLevel,
        public string $territory,
        public string $variable,
        public string $period,
        public ?array $classifications = null,
    ) {}
}
