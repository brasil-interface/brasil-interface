<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Public identification details of a senator (senado.R5, senado.R6, DEC-512). */
final readonly class Senator
{
    public function __construct(
        public string $code,
        public string $name,
        public string $fullName,
        public string $gender,
        public ?string $party,
        public string $uf,
        public ?string $photoUrl,
        public ?string $pageUrl,
        public ?string $email,
    ) {}
}
