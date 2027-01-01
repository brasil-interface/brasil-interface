<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** What Govbr::exchangeCode needs (govbr.R4). var_dump and print_r show nothing secret (govbr.R8). */
final readonly class GovbrExchangeRequest
{
    /**
     * @param string $redirectUri   the same address as in the authorization request
     * @param string $code          the code that came back to redirectUri; it works once
     * @param string $state         the state that came back to redirectUri
     * @param string $expectedState the state kept in the user's session
     * @param string $expectedNonce the nonce kept in the user's session
     * @param string $codeVerifier  the code verifier kept in the user's session
     * @param string $issuer        as in GovbrAuthorizationRequest
     */
    public function __construct(
        public string $clientId,
        #[\SensitiveParameter]
        public string $clientSecret,
        public string $redirectUri,
        #[\SensitiveParameter]
        public string $code,
        #[\SensitiveParameter]
        public string $state,
        #[\SensitiveParameter]
        public string $expectedState,
        #[\SensitiveParameter]
        public string $expectedNonce,
        #[\SensitiveParameter]
        public string $codeVerifier,
        public string $issuer = Govbr::PRODUCTION_ISSUER,
    ) {}

    /** @return array<string, string> */
    public function __debugInfo(): array
    {
        return ['clientId' => $this->clientId, 'redirectUri' => $this->redirectUri, 'issuer' => $this->issuer];
    }
}
