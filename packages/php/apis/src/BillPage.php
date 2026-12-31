<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One page of legislative bills from GET /api/v2/proposicoes (camara.R7). */
final readonly class BillPage
{
    /** @param list<BillSummary> $items */
    public function __construct(
        public array $items,
        public bool $hasMore,
    ) {}
}
