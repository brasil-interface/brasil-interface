<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Result of Payroll::calculateIrpf(). */
final readonly class IrpfResult
{
    public function __construct(
        public string $tax,
        public string $taxBeforeReduction,
        public string $reduction,
        public string $taxableBase,
        public string $deductionUsed,
        public bool $usedSimplified,
        public string $act,
    ) {}
}
