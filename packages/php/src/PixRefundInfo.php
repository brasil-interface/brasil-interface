<?php

declare(strict_types=1);

namespace BrasilInterface;

/** A refund of a received Pix, from PixPayment::getRefunds(). A field the notice does not have is null. */
final readonly class PixRefundInfo
{
    public function __construct(
        /** The end-to-end id of the Pix. */
        public string $endToEndId,
        /** The id the receiver gave the refund. */
        public string $refundId,
        /** The id of the refund in the Pix system (`rtrId`). */
        public string $returnId,
        public string $amount,
        /** `EM_PROCESSAMENTO`, `DEVOLVIDO`, `NAO_REALIZADO`, or a status the API adds later. */
        public string $status,
        public string $nature,
        public ?string $requestedAt,
        public ?string $settledAt,
        /** Why it was refused, if it was. */
        public ?string $reason,
    ) {}
}
