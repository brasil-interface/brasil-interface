<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One available daily period from ConsultaDatas (newest first, bcbRates.R11). */
final readonly class DailyPeriod
{
    public function __construct(
        public string $startDate,
        public string $endDate,
    ) {}
}
