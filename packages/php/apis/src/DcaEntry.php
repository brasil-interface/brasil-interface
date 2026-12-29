<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

final readonly class DcaEntry
{
    public function __construct(
        public int $year,
        public string $institution,
        public int $ibgeCode,
        public string $uf,
        public string $annex,
        public string $label,
        public string $column,
        public string $accountCode,
        public string $account,
        public string $value,
        public int $population,
    ) {}
}
