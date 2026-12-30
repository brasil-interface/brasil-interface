<?php

declare(strict_types=1);

namespace BrasilInterface;

/** The fields of a confirmation request for PixAutomatic::buildConfirmation(). The optional one is null when absent. */
final readonly class ConfirmationInput
{
    public function __construct(
        /** The recurrence id (pixAutomatic.R9). */
        public string $recurrenceId,
        /** When the request expires, such as `2026-01-31T23:59:59-03:00` (pixAutomatic.R10). */
        public string $expiresAt,
        /** The CPF or CNPJ of the payer, masked or not (pixAutomatic.R11). */
        public string $payerTaxId,
        /** The ISPB of the PSP of the payer (pixAutomatic.R11). */
        public string $ispb,
        /** The account of the payer (pixAutomatic.R11). */
        public string $account,
        /** The branch of the payer (pixAutomatic.R11). */
        public ?string $branch = null,
    ) {}
}
