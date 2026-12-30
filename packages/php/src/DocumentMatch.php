<?php

declare(strict_types=1);

namespace BrasilInterface;

/**
 * A CPF or CNPJ that DocumentScan::find found in a text (documentScan.R7). `type` is `cpf` or `cnpj`; `value` is the
 * canonical form (11 digits, or 14 characters in upper case); `start` and `end` count code points from zero, and `end`
 * is the position right after the last character.
 */
final readonly class DocumentMatch
{
    public function __construct(
        public string $type,
        public string $value,
        public int $start,
        public int $end,
    ) {}
}
