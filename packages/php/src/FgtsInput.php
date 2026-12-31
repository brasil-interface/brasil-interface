<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Input for Payroll::calculateFgts(). */
final readonly class FgtsInput
{
    public function __construct(
        public string $grossSalary,
        public ?string $category = null,
    ) {}
}
