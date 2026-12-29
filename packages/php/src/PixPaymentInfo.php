<?php

declare(strict_types=1);

namespace BrasilInterface;

/** A received Pix, from PixPayment::getPayments(). A field the notice does not have is null. */
final readonly class PixPaymentInfo
{
    public function __construct(
        /** The end-to-end id, unique for each Pix. */
        public string $endToEndId,
        /** The amount in reais, such as `110.00`. */
        public string $amount,
        /** When it was paid, as the PSP writes it. */
        public string $paidAt,
        /** The txid of the charge it pays, if any. */
        public ?string $txid,
        /** The Pix key that received. */
        public ?string $receiver,
        /** The text the payer wrote. */
        public ?string $message,
    ) {}
}
