<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/**
 * What every function of ReceivedInvoice needs. var_dump, print_r and json_encode hide the key, the certificate and the
 * taxpayer, and serialize fails (receivedInvoice.R10). var_export and a cast to array show them: PHP cannot stop those.
 */
abstract readonly class ReceivedInvoiceRequest implements \JsonSerializable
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

    /** @return array<mixed> */
    #[\Override]
    public function jsonSerialize(): array
    {
        return $this->__debugInfo();
    }

    /** @return array<mixed> */
    public function __serialize(): array
    {
        throw new \LogicException('a request has a private key, and is not serialized');
    }
}
