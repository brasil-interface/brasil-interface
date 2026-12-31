<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Result of Payroll::calculateInss(). */
final readonly class InssResult
{
    public function __construct(
        public string $contribution,
        public string $contributionBase,
        public string $ceiling,
        public string $effectiveRate,
        public string $act,
    ) {}
}
