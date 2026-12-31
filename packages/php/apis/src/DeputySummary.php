<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One federal deputy row from GET /api/v2/deputados (camara.R5). */
final readonly class DeputySummary
{
    public function __construct(
        public int $id,
        public string $name,
        public string $party,
        public string $uf,
        public int $legislature,
        public ?string $photo,
        public ?string $email,
    ) {}
}
