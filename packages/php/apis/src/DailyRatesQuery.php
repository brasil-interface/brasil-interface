<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Query parameters for BcbRates::listDailyRates (bcbRates.R2, R3, R9). */
final readonly class DailyRatesQuery
{
    public function __construct(
        public string $startDate,
        public ?string $segment = null,
        public ?string $modality = null,
        public ?int $page = null,
    ) {}
}
