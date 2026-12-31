<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Input for Payroll::calculateInss(). */
final readonly class InssInput
{
    public function __construct(
        public string $grossSalary,
        public string $month,
    ) {}
}
