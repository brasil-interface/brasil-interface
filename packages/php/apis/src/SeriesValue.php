<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One observation of an IPEADATA time series (ipeadata.R4). */
final readonly class SeriesValue
{
    public function __construct(
        public string $code,
        public string $date,
        public ?string $value,
        public string $territoryLevel,
        public string $territoryCode,
    ) {}
}
