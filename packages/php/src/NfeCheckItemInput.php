<?php

declare(strict_types=1);

namespace BrasilInterface;

/** The fields of one NF-e item for NfeCheck::checkItem(). */
final readonly class NfeCheckItemInput
{
    public function __construct(
        public string $ncmCode,
        public string $cfopCode,
        public string $taxSituation,
        public string $quantity,
        public string $unitPrice,
        public int $itemTotalCents,
    ) {}
}
