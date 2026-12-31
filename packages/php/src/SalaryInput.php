<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Input for Payroll::calculateSalary(). */
final readonly class SalaryInput
{
    public function __construct(
        public string $grossSalary,
        public string $month,
        public ?int $dependents = null,
        public ?string $alimony = null,
        public ?string $otherDeductions = null,
        public ?string $fgtsCategory = null,
    ) {}
}
