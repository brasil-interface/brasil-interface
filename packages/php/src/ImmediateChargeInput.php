<?php

declare(strict_types=1);

namespace BrasilInterface;

/** The fields of an immediate charge for PixCharge::buildImmediate(). The optional ones are null when absent. */
final readonly class ImmediateChargeInput
{
    public function __construct(
        /** The Pix key that receives (pixCharge.R4). */
        public string $receiver,
        /** The amount in reais, such as `37.00` (pixCharge.R5). */
        public string $amount,
        /** The CPF or CNPJ of the payer, masked or not (pixCharge.R6). Comes with `payerName`. */
        public ?string $payerTaxId = null,
        /** The name of the payer, up to 200 characters (pixCharge.R7). */
        public ?string $payerName = null,
        /** The time to live in seconds (pixCharge.R8). Without it, one day. */
        public ?string $expiration = null,
        /** The text shown to the payer, up to 140 characters (pixCharge.R9). */
        public ?string $message = null,
    ) {}
}
