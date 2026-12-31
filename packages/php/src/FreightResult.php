<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Result of Freight::calculate() (freight.R6). */
final readonly class FreightResult
{
    public function __construct(
        /** The minimum freight floor in reais: `"3289.82"`. */
        public string $floor,
        /** The distance coefficient, in reais per kilometre. */
        public string $ccd,
        /** The loading and unloading coefficient, in reais. */
        public string $cc,
        /** The axle column used, which can differ from the count asked (freight.R4). */
        public int $axles,
        /** The official act of the table. */
        public string $act,
        /** The first day of the table. */
        public string $validFrom,
        /** The last day of the table. */
        public string $validUntil,
    ) {}
}
