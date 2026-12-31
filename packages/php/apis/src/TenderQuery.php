<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Query parameters for {@see Pncp::listTenders()} (pncp.R2). */
final readonly class TenderQuery
{
    public function __construct(
        public string $startDate,
        public string $endDate,
        public int $modality,
        public ?int $page = null,
    ) {}
}
