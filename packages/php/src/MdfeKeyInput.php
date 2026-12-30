<?php

declare(strict_types=1);

namespace BrasilInterface;

/** The fields of an MDF-e access key for MdfeKey::build(). All are text, and none is trimmed. */
final readonly class MdfeKeyInput
{
    public function __construct(
        public string $uf,
        public string $yearMonth,
        public string $issuer,
        public string $series,
        public string $number,
        public string $emissionType,
        public string $numericCode,
    ) {}
}
