<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Public government organ metadata returned by PNCP (pncp.R6). */
final readonly class Organ
{
    public function __construct(
        public string $cnpj,
        public string $legalName,
        public ?string $tradeName,
        public ?string $legalNatureCode,
        public ?string $legalNature,
        public ?string $sphere,
        public ?string $power,
        public ?string $status,
        public bool $active,
        public bool $validated,
    ) {}
}
