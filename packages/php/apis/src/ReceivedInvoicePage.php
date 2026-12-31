<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** The answer of ReceivedInvoice::listSince (receivedInvoice.R7). */
final readonly class ReceivedInvoicePage
{
    /**
     * @param list<ReceivedDocument> $documents at most 50, in the order sent
     * @param string                 $lastNsu   keep it, and send it as the next `afterNsu`
     * @param bool                   $hasMore   when false, wait one hour before the next call: an earlier one blocks the CNPJ
     */
    public function __construct(
        public array $documents,
        public string $lastNsu,
        public string $maxNsu,
        public bool $hasMore,
    ) {}
}
