<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Input fields for NfseDps::buildId() (nfseDps.R3). */
final readonly class NfseDpsIdInput
{
    public function __construct(
        public string $municipalityCode,
        public string $inscType,
        public string $insc,
        public string $series,
        public string $number,
    ) {}
}
