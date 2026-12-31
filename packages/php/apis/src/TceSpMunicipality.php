<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** A São Paulo municipality audited by TCE-SP (tceSp.R3). */
final readonly class TceSpMunicipality
{
    public function __construct(
        public string $slug,
        public string $name,
    ) {}
}
