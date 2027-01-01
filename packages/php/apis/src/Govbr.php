<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\JsonLimits;
use BrasilInterface\Apis\Internal\Reply;
use BrasilInterface\Apis\Internal\Text;
use Firebase\JWT\BeforeValidException;
use Firebase\JWT\JWK;
use Firebase\JWT\JWT;

/** gov.br Login Único, for public bodies only: a production credential needs an official government domain (govbr.R1 to R8). */
final class Govbr
{
    public const PRODUCTION_ISSUER = 'https://sso.acesso.gov.br/';
    public const STAGING_ISSUER = 'https://sso.staging.acesso.gov.br/';
    public const DEFAULT_SCOPE = 'openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken';
    private const LOCAL_ISSUER = '/\Ahttp:\/\/127\.0\.0\.1:([1-9][0-9]{0,4})\/\z/';
    private const VERIFIER = '/\A[A-Za-z0-9\-._~]{43,128}\z/';

    /**
     * The address of the gov.br login page, with PKCE (govbr.R2, govbr.R3).
     *
     * @throws BrasilInterfaceApiException on a bad argument
     */
    public static function authorizationUrl(#[\SensitiveParameter] GovbrAuthorizationRequest $request): string
    {
        $fn = 'govbr.authorizationUrl';
        $root = self::issuerOf($fn, $request->issuer);
        self::requireText($fn, 'govbr.R2', [
            'clientId' => $request->clientId,
            'redirectUri' => $request->redirectUri,
            'state' => $request->state,
            'nonce' => $request->nonce,
            'scope' => $request->scope,
        ]);
        if (!\in_array('openid', \explode(' ', $request->scope), true)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'scope', 'govbr.R2', 'scope must include openid');
        }
        self::requireVerifier($fn, $request->codeVerifier);

        return $root . 'authorize?' . \http_build_query([
            'response_type' => 'code',
            'client_id' => $request->clientId,
            'scope' => $request->scope,
            'redirect_uri' => $request->redirectUri,
            'nonce' => $request->nonce,
            'state' => $request->state,
            'code_challenge' => JWT::urlsafeB64Encode(\hash('sha256', $request->codeVerifier, true)),
            'code_challenge_method' => 'S256',
        ], '', '&', \PHP_QUERY_RFC3986);
    }

    /**
     * Trades the code for the ID token (govbr.R5), checks the token (govbr.R6) and returns who logged in.
     *
     * @throws BrasilInterfaceApiException on a bad argument, a refused code or client, a network failure, or a token that fails a check
     */
    public static function exchangeCode(
        #[\SensitiveParameter]
        GovbrExchangeRequest $request,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): GovbrSession {
        $fn = 'govbr.exchangeCode';
        $root = self::issuerOf($fn, $request->issuer);
        self::requireText($fn, 'govbr.R4', [
            'clientId' => $request->clientId,
            'clientSecret' => $request->clientSecret,
            'redirectUri' => $request->redirectUri,
            'code' => $request->code,
            'state' => $request->state,
            'expectedState' => $request->expectedState,
            'expectedNonce' => $request->expectedNonce,
        ]);
        self::requireVerifier($fn, $request->codeVerifier);
        $client = Http::client($fn, $root, null, $timeout, $userAgent);
        if ($request->state !== $request->expectedState) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: state is not the one of this session", rule: 'govbr.R4', field: 'state');
        }
        $reply = Http::send($client, '/token', Http::MEBIBYTE, [
            'grant_type' => 'authorization_code',
            'code' => $request->code,
            'redirect_uri' => $request->redirectUri,
            'code_verifier' => $request->codeVerifier,
        ], "{$request->clientId}:{$request->clientSecret}");
        if ($reply->status === 400) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: gov.br refused the code", rule: 'govbr.R5', field: 'code');
        }
        if ($reply->status === 401 || $reply->status === 403) {
            throw new BrasilInterfaceApiException(ApiErrorKind::Auth, $fn, "{$fn}: HTTP {$reply->status}", rule: 'govbr.R5');
        }
        $token = self::objectOf($fn, $reply)['id_token'] ?? null;
        if (!\is_string($token)) {
            throw self::rejected($fn, 'govbr.R5', 'the reply has no id_token');
        }
        $keySet = self::objectOf($fn, Http::send($client, '/jwk', Http::MEBIBYTE));
        $claims = self::claimsOf($token, $keySet);

        return ($claims === null ? null : self::sessionOf($claims, $root, $request))
            ?? throw self::rejected($fn, 'govbr.R6', 'the id_token did not pass the checks');
    }

    private static function rejected(string $fn, string $rule, string $what): BrasilInterfaceApiException
    {
        return new BrasilInterfaceApiException(ApiErrorKind::Upstream, $fn, "{$fn}: {$what}", rule: $rule);
    }

    /** @param array<string, string> $values */
    private static function requireText(string $fn, string $rule, #[\SensitiveParameter] array $values): void
    {
        foreach ($values as $field => $value) {
            if (Text::trimmed($value) === '') {
                throw BrasilInterfaceApiException::badArgument($fn, $field, $rule, "{$field} must be text that is not blank");
            }
        }
    }

    private static function requireVerifier(string $fn, #[\SensitiveParameter] string $verifier): void
    {
        if (\preg_match(self::VERIFIER, $verifier) !== 1) {
            throw BrasilInterfaceApiException::badArgument($fn, 'codeVerifier', 'govbr.R3', 'codeVerifier must be 43 to 128 of A-Z a-z 0-9 - . _ ~');
        }
    }

    /** The issuer with its final slash (govbr.R1). */
    private static function issuerOf(string $fn, string $given): string
    {
        $issuer = \str_ends_with($given, '/') ? $given : "{$given}/";
        if (\in_array($issuer, [self::PRODUCTION_ISSUER, self::STAGING_ISSUER], true)
            || (\preg_match(self::LOCAL_ISSUER, $issuer, $local) === 1 && (int) $local[1] <= 65535)) {
            return $issuer;
        }

        throw BrasilInterfaceApiException::badArgument($fn, 'issuer', 'govbr.R1', 'issuer must be a gov.br issuer or http://127.0.0.1:<port>/');
    }

    /**
     * The JSON object of a 200 reply, else upstream (govbr.R5).
     *
     * @return array<mixed>
     */
    private static function objectOf(string $fn, #[\SensitiveParameter] Reply $reply): array
    {
        if ($reply->status !== 200) {
            throw self::rejected($fn, 'govbr.R5', "HTTP {$reply->status}");
        }
        $body = JsonLimits::readable($reply->body) ? \json_decode($reply->body, true) : null;

        return \is_array($body) ? $body : throw self::rejected($fn, 'govbr.R5', 'the reply is not a JSON object');
    }

    /**
     * The claims of a token signed with RS256 by the one RSA key of the jwk reply that its header names, else null. The library
     * checks the signature, the algorithm and the 2048 bits. It takes a `kid` that is not text and ignores a critical extension
     * (`crit`, RFC 7515 section 4.1.11), so both are refused here.
     *
     * @param array<mixed> $keySet
     */
    private static function claimsOf(#[\SensitiveParameter] string $token, array $keySet): ?object
    {
        try {
            $header = (array) JWT::jsonDecode(JWT::urlsafeB64Decode(\explode('.', $token)[0]));
            $kid = $header['kid'] ?? null;
            $keys = \array_filter(
                (array) ($keySet['keys'] ?? []),
                static fn(mixed $key): bool => \is_array($key)
                    && ($key['kid'] ?? null) === $kid
                    && ($key['kty'] ?? null) === 'RSA'
                    && ($key['use'] ?? 'sig') === 'sig'
                    && ($key['alg'] ?? 'RS256') === 'RS256',
            );
            if (!\is_string($kid) || \array_key_exists('crit', $header) || \count($keys) !== 1) {
                return null;
            }

            $exponent = \reset($keys)['e'] ?? null;
            // With the exponent 1, anyone can make a signature, and OpenSSL takes it.
            if (!\is_string($exponent) || \hexdec(\bin2hex(JWT::urlsafeB64Decode($exponent))) < 3) {
                return null;
            }

            return JWT::decode($token, JWK::parseKeySet(['keys' => $keys], 'RS256'));
        } catch (BeforeValidException $early) {
            // The signature is good. The library refuses an `iat` in the future, which is no rule here: it would refuse a good
            // login when this clock is a second behind the one of gov.br. sessionOf checks `nbf`.
            return $early->getPayload();
        } catch (\Throwable) {
            // The errors of the library carry the claims, so none goes on (govbr.R8).
            return null;
        }
    }

    /**
     * Who logged in, or null when a claim fails a check of govbr.R6. The library does not check `iss` and `aud`, takes a token
     * with no `exp`, and allows the tolerance of its global `JWT::$leeway`, so the times are checked again here.
     */
    private static function sessionOf(
        #[\SensitiveParameter]
        object $payload,
        string $issuer,
        #[\SensitiveParameter]
        GovbrExchangeRequest $request,
    ): ?GovbrSession {
        $claims = (array) $payload;
        $sub = $claims['sub'] ?? null;
        $aud = $claims['aud'] ?? null;
        $exp = $claims['exp'] ?? null;
        $now = \time();
        if (!\is_string($sub)
            || Text::trimmed($sub) === ''
            || ($claims['iss'] ?? null) !== $issuer
            || !\in_array($request->clientId, \is_array($aud) ? $aud : [$aud], true)
            || (\array_key_exists('azp', $claims) && $claims['azp'] !== $request->clientId)
            || ($claims['nonce'] ?? null) !== $request->expectedNonce
            || !self::isNumber($exp)
            || $exp <= $now
            || (\array_key_exists('nbf', $claims) && !(self::isNumber($claims['nbf']) && $claims['nbf'] <= $now))) {
            return null;
        }
        $amr = $claims['amr'] ?? null;
        $ways = \is_array($amr) ? \array_values(\array_filter($amr, \is_string(...))) : null;
        $reliability = $claims['reliability_info'] ?? null;

        return new GovbrSession(
            $sub,
            $issuer,
            (int) $exp,
            self::textOrNull($claims['name'] ?? null),
            self::textOrNull($claims['email'] ?? null),
            // The guide shows the text "true" where OpenID Connect has a boolean (govbr.R7).
            match ($claims['email_verified'] ?? null) {
                true, 'true' => true,
                false, 'false' => false,
                default => null,
            },
            $ways === $amr ? $ways : null,
            $reliability instanceof \stdClass ? self::textOrNull($reliability->level ?? null) : null,
        );
    }

    /** @phpstan-assert-if-true int|float $value */
    private static function isNumber(mixed $value): bool
    {
        return \is_int($value) || \is_float($value);
    }

    private static function textOrNull(#[\SensitiveParameter] mixed $value): ?string
    {
        return \is_string($value) ? $value : null;
    }
}
