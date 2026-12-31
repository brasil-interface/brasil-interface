<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Input for Payroll::calculateIrpf(). */
final readonly class IrpfInput
{
    public function __construct(
        public string $grossSalary,
        public string $month,
        public ?string $inss = null,
        public ?int $dependents = null,
        public ?string $alimony = null,
        public ?string $otherDeductions = null,
    ) {}
}
