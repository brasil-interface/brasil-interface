<?php

declare(strict_types=1);

namespace BrasilInterface;

/** One structural issue found in a SPED EFD file. */
final readonly class SpedIssue
{
    public function __construct(
        public int $line,
        public string $register,
        public string $code,
        public string $message,
    ) {}
}
