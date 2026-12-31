<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Legislative matter returned by /dadosabertos/processo (senado.R7). */
final readonly class Matter
{
    public function __construct(
        public int $id,
        public int $code,
        public string $identification,
        public bool $inProgress,
        public ?string $documentType,
        public ?string $summary,
        public ?string $author,
        /** ISO date YYYY-MM-DD, or null. */
        public ?string $presentedOn,
        public ?string $currentStatus,
        public ?string $document,
    ) {}
}
