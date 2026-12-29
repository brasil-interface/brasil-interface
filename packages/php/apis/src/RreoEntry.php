<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

final readonly class RreoEntry
{
    public function __construct(
        public int $year,
        public string $statementType,
        public int $period,
        public string $periodicity,
        public string $institution,
        public int $ibgeCode,
        public string $uf,
        public int $population,
        public string $annex,
        public string $sphere,
        public string $label,
        public string $column,
        public string $accountCode,
        public string $account,
        public string $value,
    ) {}
}
