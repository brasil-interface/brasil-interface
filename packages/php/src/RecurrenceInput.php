<?php

declare(strict_types=1);

namespace BrasilInterface;

/** The fields of a recurrence for PixAutomatic::buildRecurrence(). The optional ones are null when absent. */
final readonly class RecurrenceInput
{
    public function __construct(
        /** The number of the contract, up to 35 characters (pixAutomatic.R4). */
        public string $contract,
        /** The CPF or CNPJ of the payer, masked or not (pixAutomatic.R4). */
        public string $payerTaxId,
        /** The name of the payer, up to 140 characters (pixAutomatic.R4). */
        public string $payerName,
        /** The first day, `YYYY-MM-DD` (pixAutomatic.R6). */
        public string $startDate,
        /** `SEMANAL`, `MENSAL`, `TRIMESTRAL`, `SEMESTRAL` or `ANUAL` (pixAutomatic.R5). */
        public string $frequency,
        /** `NAO_PERMITE` or `PERMITE_3R_7D` (pixAutomatic.R5). */
        public string $retryPolicy,
        /** The last day (pixAutomatic.R6). Without it, there is no end. */
        public ?string $endDate = null,
        /** What is charged, up to 35 characters (pixAutomatic.R4). */
        public ?string $description = null,
        /** The fixed amount in reais (pixAutomatic.R7). */
        public ?string $amount = null,
        /** When the amount varies, the lowest maximum the payer can set (pixAutomatic.R7). */
        public ?string $minimumAmount = null,
        /** The number of the location, to show a QR code (pixAutomatic.R8). */
        public ?string $location = null,
        /** The txid of the charge that is paid when the payer authorises (pixAutomatic.R8). */
        public ?string $txid = null,
    ) {}
}
