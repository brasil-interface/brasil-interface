<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Result of Payroll::calculateSalary(). */
final readonly class SalaryResult
{
    public function __construct(
        public string $grossSalary,
        public string $inss,
        public string $irpf,
        public string $netSalary,
        public string $fgts,
    ) {}
}
