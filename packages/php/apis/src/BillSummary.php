<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One legislative bill row from GET /api/v2/proposicoes (camara.R7). */
final readonly class BillSummary
{
    public function __construct(
        public int $id,
        public string $billType,
        public int $typeCode,
        public int $number,
        public int $year,
        public string $summary,
        public ?string $presentedAt,
    ) {}
}
