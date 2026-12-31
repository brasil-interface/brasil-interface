<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Public details of one deputy from GET /api/v2/deputados/{deputyId} (camara.R6, DEC-501). */
final readonly class Deputy
{
    public function __construct(
        public int $id,
        public string $name,
        public string $civilName,
        public string $party,
        public string $uf,
        public int $legislature,
        public ?string $status,
        public ?string $email,
        public ?string $photo,
        public ?string $education,
        public ?string $birthUf,
        public ?string $birthCity,
        public ?string $website,
    ) {}
}
