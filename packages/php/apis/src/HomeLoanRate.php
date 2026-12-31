<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One monthly home-loan average rate row (tipoModalidade = 'M', not a credit offer). */
final readonly class HomeLoanRate
{
    public function __construct(
        public string $yearMonth,
        public string $monthLabel,
        public string $modality,
        public int $position,
        public string $institution,
        public string $cnpj8,
        public string $ratePerMonth,
        public string $ratePerYear,
    ) {}
}
