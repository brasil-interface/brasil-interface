<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Result of NfseDps::parseId() (nfseDps.R2). */
final readonly class NfseDpsIdInfo
{
    public function __construct(
        public string $municipalityCode,
        public string $inscType,
        public string $insc,
        public string $series,
        public string $number,
    ) {}
}
