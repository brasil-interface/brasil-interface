<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/**
 * What Govbr::authorizationUrl needs (govbr.R2). Make a new random state, nonce and codeVerifier for each login, and keep
 * them in the user's session. var_dump and print_r show none of the three (govbr.R8).
 */
final readonly class GovbrAuthorizationRequest
{
    /**
     * @param string $codeVerifier 43 to 128 characters (govbr.R3)
     * @param string $scope        must include `openid`
     * @param string $issuer       Govbr::PRODUCTION_ISSUER, Govbr::STAGING_ISSUER, or `http://127.0.0.1:<port>/` for the fake server
     */
    public function __construct(
        public string $clientId,
        public string $redirectUri,
        #[\SensitiveParameter]
        public string $state,
        #[\SensitiveParameter]
        public string $nonce,
        #[\SensitiveParameter]
        public string $codeVerifier,
        public string $scope = Govbr::DEFAULT_SCOPE,
        public string $issuer = Govbr::PRODUCTION_ISSUER,
    ) {}

    /** @return array<string, string> */
    public function __debugInfo(): array
    {
        return ['clientId' => $this->clientId, 'redirectUri' => $this->redirectUri, 'scope' => $this->scope, 'issuer' => $this->issuer];
    }
}
