<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/**
 * One monthly municipal revenue row from TCE-SP (tceSp.R4).
 *
 * `$amount` stays verbatim in Brazilian format (e.g. `"3.792,38"`), without numeric conversion (DEC-681).
 */
final readonly class Revenue
{
    public function __construct(
        public string $agency,
        public string $month,
        public string $source,
        public string $application,
        public string $heading,
        public string $subheading,
        public string $amount,
    ) {}
}
