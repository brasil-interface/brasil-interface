<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

/** Who logged in (govbr.R7). An optional value that gov.br did not send is null. */
final readonly class GovbrSession
{
    /**
     * @param string            $sub       the CPF, as gov.br sent it
     * @param string            $issuer    the issuer, with its final slash
     * @param int               $expiresAt seconds since 1970 when the ID token ends
     * @param list<string>|null $amr       how the user logged in, e.g. `passwd`
     * @param ?string           $level     the account level, e.g. `gold`
     */
    public function __construct(
        public string $sub,
        public string $issuer,
        public int $expiresAt,
        public ?string $name,
        public ?string $email,
        public ?bool $emailVerified,
        public ?array $amr,
        public ?string $level,
    ) {}
}
