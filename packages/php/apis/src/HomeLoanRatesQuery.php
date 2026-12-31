<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Query parameters for BcbRates::listHomeLoanRates (bcbRates.R1 to R3). */
final readonly class HomeLoanRatesQuery
{
    public function __construct(
        public string $yearMonth,
        public ?string $modality = null,
        public ?int $page = null,
    ) {}
}
