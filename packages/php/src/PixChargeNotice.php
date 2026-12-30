<?php

declare(strict_types=1);

namespace BrasilInterface;

/** A charge that changed, from PixPayment::getCharges(). A field the notice does not have is null. */
final readonly class PixChargeNotice
{
    public function __construct(
        /** `immediate` or `due`. */
        public string $type,
        public string $txid,
        /** `ATIVA`, `CONCLUIDA` and others, as the PSP writes it. */
        public string $status,
        public ?string $amount,
        /** The Pix code to copy and paste. */
        public ?string $pixCode,
    ) {}
}
