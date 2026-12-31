<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Public details of one legislative bill from GET /api/v2/proposicoes/{billId} (camara.R7). */
final readonly class Bill
{
    public function __construct(
        public int $id,
        public string $billType,
        public int $typeCode,
        public int $number,
        public int $year,
        public string $summary,
        public ?string $presentedAt,
        public ?string $typeDescription,
        public ?string $detailedSummary,
        public ?string $keywords,
        public ?string $status,
        public ?string $statusBody,
        public ?string $fullText,
    ) {}
}
