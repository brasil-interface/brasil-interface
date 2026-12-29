<?php

declare(strict_types=1);

namespace BrasilInterface;

/** The fields of a charge with a due date for PixCharge::buildDue(). The optional ones are null when absent. */
final readonly class DueChargeInput
{
    public function __construct(
        /** The Pix key that receives (pixCharge.R4). */
        public string $receiver,
        /** The amount in reais, such as `123.45` (pixCharge.R5). */
        public string $amount,
        /** The due date, `YYYY-MM-DD` (pixCharge.R10). */
        public string $dueDate,
        /** The CPF or CNPJ of the payer, masked or not (pixCharge.R6). */
        public string $payerTaxId,
        /** The name of the payer, up to 200 characters (pixCharge.R7). */
        public string $payerName,
        /** For how many days after the due date it can be paid (pixCharge.R11). Without it, 30. */
        public ?string $validityDays = null,
        /** `1` fixed amount, `2` percent (pixCharge.R12). */
        public ?string $fineType = null,
        public ?string $fineValue = null,
        /** `1` to `8`: amount or percent, per day, month or year, in calendar or business days (pixCharge.R13). */
        public ?string $interestType = null,
        public ?string $interestValue = null,
        /** `1` fixed amount, `2` percent (pixCharge.R14). */
        public ?string $rebateType = null,
        public ?string $rebateValue = null,
        /** `1` and `2` until `discountDate`; `3` to `6` for each day of early payment (pixCharge.R15). */
        public ?string $discountType = null,
        public ?string $discountValue = null,
        /** The last day of a discount of type `1` or `2`. */
        public ?string $discountDate = null,
        /** The text shown to the payer, up to 140 characters (pixCharge.R9). */
        public ?string $message = null,
    ) {}
}
