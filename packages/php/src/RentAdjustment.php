<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Result of Rent::adjust(). */
final readonly class RentAdjustment
{
    public function __construct(
        /** The adjusted rent, with two places: `"1093.00"`. */
        public string $amount,
        /** The accumulated factor of the index, with eight places: `"1.09299949"`. */
        public string $factor,
    ) {}
}
