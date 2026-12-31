<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One public TCU ruling (acórdão, tcu.R3). */
final readonly class Ruling
{
    public function __construct(
        public string $key,
        public string $type,
        public string $year,
        public string $title,
        public string $number,
        public ?string $minutesNumber,
        public string $panel,
        public string $sessionDate,
        public string $rapporteur,
        public string $status,
        public ?string $summary,
        public ?string $file,
        public ?string $pdf,
        public ?string $link,
    ) {}
}
