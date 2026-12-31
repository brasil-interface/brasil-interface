<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One activated electricity tariff flag record (aneel.R3). */
final readonly class TariffFlag
{
    public function __construct(
        public int $id,
        public string $generatedDate,
        public string $competenceDate,
        public string $flagName,
        /** Raw value verbatim from VlrAdicionalBandeira (including ",00" for Verde). */
        public string $additionalValue,
    ) {}
}
