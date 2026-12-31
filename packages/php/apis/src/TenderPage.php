<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One page of {@see Tender} notices (pncp.R4). */
final readonly class TenderPage
{
    /** @param list<Tender> $items */
    public function __construct(
        public array $items,
        public bool $hasMore,
    ) {}
}
