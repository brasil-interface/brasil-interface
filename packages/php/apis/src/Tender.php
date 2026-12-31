<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Public procurement notice summary returned by PNCP (pncp.R4). */
final readonly class Tender
{
    public function __construct(
        public string $controlNumber,
        public string $purchaseNumber,
        public int $year,
        public ?string $process,
        public string $organCnpj,
        public string $organName,
        public string $unitName,
        public string $municipality,
        public string $uf,
        public int $modalityId,
        public string $modalityName,
        public string $status,
        public string $description,
        public ?string $estimatedTotal,
        public string $publishedAt,
    ) {}
}
