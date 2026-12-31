<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** What every function of ReceivedInvoice needs. var_dump and print_r hide the key, the certificate and the taxpayer (receivedInvoice.R10). */
abstract readonly class ReceivedInvoiceRequest
{
    /**
     * @param string  $certificatePem the certificate of the company or person in PEM, then any others of its chain
     * @param string  $privateKeyPem  the key of the certificate in PEM, not encrypted; keep it as you keep a password
     * @param string  $taxId          the CNPJ, letters included, or the CPF to read for, with or without its mask
     * @param ?string $environment    `production` (the default) or `test`
     * @param ?string $stateCode      the IBGE code of a state, e.g. `35`
     */
    public function __construct(
        #[\SensitiveParameter]
        public string $certificatePem,
        #[\SensitiveParameter]
        public string $privateKeyPem,
        #[\SensitiveParameter]
        public string $taxId,
        public ?string $environment = null,
        public ?string $stateCode = null,
    ) {}

    /** @return array<mixed> */
    public function __debugInfo(): array
    {
        return \array_diff_key(\get_object_vars($this), ['certificatePem' => 0, 'privateKeyPem' => 0, 'taxId' => 0]);
    }
}
