<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Result of Sped::checkStructure. */
final readonly class SpedCheckResult
{
    /** @param list<SpedIssue> $issues */
    public function __construct(
        public bool $valid,
        public int $lineCount,
        public array $issues,
    ) {}
}
