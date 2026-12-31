<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Input fields for Termination::calculate(). */
final readonly class TerminationInput
{
    public function __construct(
        public string $grossSalary,
        public string $admissionDate,
        public string $terminationDate,
        public string $terminationType,
        public string $noticeMode,
        public ?int $expiredVacationPeriods = null,
        public ?string $fgtsBalance = null,
    ) {}
}
