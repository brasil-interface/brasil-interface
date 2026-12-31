<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One page of tariff flags (aneel.R3). */
final readonly class TariffFlagPage
{
    /** @param list<TariffFlag> $items */
    public function __construct(
        public array $items,
        public bool $hasMore,
    ) {}
}
