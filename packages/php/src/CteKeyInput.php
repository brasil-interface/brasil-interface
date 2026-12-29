<?php

declare(strict_types=1);

namespace BrasilInterface;

/** The fields of a CT-e access key for CteKey::build(). All are text, and none is trimmed. */
final readonly class CteKeyInput
{
    public function __construct(
        public string $uf,
        public string $yearMonth,
        public string $issuer,
        public string $model,
        public string $series,
        public string $number,
        public string $emissionType,
        public string $numericCode,
    ) {}
}
