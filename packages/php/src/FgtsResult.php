<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Result of Payroll::calculateFgts(). */
final readonly class FgtsResult
{
    public function __construct(
        public string $deposit,
        public string $rate,
        public string $act,
    ) {}
}
