<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

final readonly class SiconfiEntity
{
    public function __construct(
        public int $ibgeCode,
        public string $name,
        public bool $isCapital,
        public string $region,
        public ?string $uf,
        public string $sphere,
        public int $year,
        public int $population,
        public string $cnpj,
    ) {}
}
