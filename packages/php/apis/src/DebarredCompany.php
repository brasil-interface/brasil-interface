<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** One debarred legal entity (CNPJ) sanctioned by TCU (tcu.R7). */
final readonly class DebarredCompany
{
    public function __construct(
        public string $caseNumber,
        public string $name,
        public ?string $cnpj,
        public ?string $municipality,
        public ?string $state,
        public string $rulingNumber,
        public string $rulingDate,
        public string $finalJudgmentDate,
        public string $sanctionEndDate,
        public string $deliberations,
        public string $tracking,
    ) {}
}
