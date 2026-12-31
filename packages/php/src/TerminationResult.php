<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Itemized result of Termination::calculate() (calculation aid only, not legal advice). */
final readonly class TerminationResult
{
    public function __construct(
        public string $salaryBalance,
        public int $noticeDays,
        public string $noticePay,
        public string $thirteenthProportional,
        public string $proportionalVacation,
        public string $proportionalVacationThird,
        public string $expiredVacation,
        public string $expiredVacationThird,
        public string $totalGross,
        public string $fgtsFine,
    ) {}
}
