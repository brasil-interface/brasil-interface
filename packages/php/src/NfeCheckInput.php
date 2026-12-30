<?php

declare(strict_types=1);

namespace BrasilInterface;

/** The fields of an already-read NF-e for NfeCheck::check(). */
final readonly class NfeCheckInput
{
    public function __construct(
        public string $accessKey,
        public string $issuerCnpj,
        public string $recipientDocument,
        public int $productsTotalCents,
        public int $discountCents,
        public int $icmsDesonCents,
        public int $additionsCents,
        public int $invoiceTotalCents,
    ) {}
}
