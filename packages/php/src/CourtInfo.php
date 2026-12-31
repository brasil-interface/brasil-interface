<?php

declare(strict_types=1);

namespace BrasilInterface;

/** A court or body (court.R6): `branch` is the J, `court` is the TR, and `code` is both, with no separator. */
final readonly class CourtInfo
{
    public function __construct(
        public string $code,
        public string $branch,
        public string $court,
        public string $acronym,
        public string $name,
    ) {}
}
