<?php

declare(strict_types=1);

namespace BrasilInterface;

/** Result of CnesType::get() and items of CnesType::list() (cnesType.R3, R4). */
final readonly class CnesTypeInfo
{
    public function __construct(
        public string $code,
        public string $description,
    ) {}
}
