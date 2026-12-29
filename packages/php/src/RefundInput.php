<?php

declare(strict_types=1);

namespace BrasilInterface;

/** The fields of a refund for PixPayment::buildRefund(). The optional ones are null when absent. */
final readonly class RefundInput
{
    public function __construct(
        /** The amount in reais to give back, such as `7.89` (pixPayment.R2). */
        public string $amount,
        /** `ORIGINAL` or `RETIRADA` (pixPayment.R3). Without it, the PSP takes `ORIGINAL`. */
        public ?string $nature = null,
        /** The text shown to the payer, up to 140 characters (pixPayment.R4). */
        public ?string $description = null,
    ) {}
}
