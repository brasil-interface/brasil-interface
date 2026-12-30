<?php

declare(strict_types=1);

namespace BrasilInterface;

/** The fields of a charge of a recurrence for PixAutomatic::buildCharge(). The optional ones are null when absent. */
final readonly class RecurringChargeInput
{
    public function __construct(
        /** The recurrence id (pixAutomatic.R9). */
        public string $recurrenceId,
        /** The amount in reais (pixAutomatic.R7). */
        public string $amount,
        /** The due date, `YYYY-MM-DD` (pixAutomatic.R6). */
        public string $dueDate,
        /** The account that receives (pixAutomatic.R11). */
        public string $account,
        /** `CORRENTE`, `POUPANCA` or `PAGAMENTO` (pixAutomatic.R12). */
        public string $accountType,
        /** The branch that receives (pixAutomatic.R11). */
        public ?string $branch = null,
        /** `true` or `false`: move the due date to a business day (pixAutomatic.R13). Without it, `true`. */
        public ?string $adjustToBusinessDay = null,
        /** The text shown to the payer, up to 140 characters (pixAutomatic.R4). */
        public ?string $message = null,
    ) {}
}
