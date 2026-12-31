<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One daily average interest rate row (tipoModalidade = 'D', not a credit offer). */
final readonly class DailyRate
{
    public function __construct(
        public string $startDate,
        public string $endDate,
        public string $segment,
        public string $modality,
        public int $position,
        public string $institution,
        public string $cnpj8,
        public string $ratePerMonth,
        public string $ratePerYear,
    ) {}
}
