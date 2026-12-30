<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Result of NfeRejection::get() (nfeRejection.R3). */
final readonly class NfeRejectionInfo
{
    public function __construct(
        public string $code,
        public string $category,
        public string $message,
        public ?string $fix,
    ) {}
}
