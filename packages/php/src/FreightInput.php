<?php

declare(strict_types=1);

namespace BrasilInterface;

/** A trip for Freight::calculate() (freight.R1 to freight.R5). `$emptyReturnKm` is null when no empty return is due. */
final readonly class FreightInput
{
    public function __construct(
        /** The day of the trip, `YYYY-MM-DD`. */
        public string $date,
        /** The ANTT table: `A`, `B`, `C` or `D` (freight.R5). */
        public string $table,
        /** The cargo type, like `granel_solido` (freight.R5). */
        public string $cargo,
        /** Every axle of the vehicle combination, 2 or more (freight.R4). */
        public int $axles,
        /** The loaded distance, like `"300"` or `"123.4"`. */
        public string $distanceKm,
        /** The distance of the empty return, when its payment is due. */
        public ?string $emptyReturnKm = null,
    ) {}
}
