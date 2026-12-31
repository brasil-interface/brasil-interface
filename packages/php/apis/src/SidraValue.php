<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One data row returned by IBGE SIDRA (ibgeSidra.R4, R5). */
final readonly class SidraValue
{
    /** @param list<SidraCategory> $classifications */
    public function __construct(
        public string $levelCode,
        public string $levelName,
        public string $territoryCode,
        public string $territoryName,
        public string $variableCode,
        public string $variableName,
        public string $periodCode,
        public string $periodName,
        public ?string $unitCode,
        public ?string $unitName,
        public array $classifications,
        public ?string $value,
        public ?string $status,
        public ?string $rangeCode,
    ) {}
}
