<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\Govbr;
use BrasilInterface\Apis\GovbrAuthorizationRequest;
use BrasilInterface\Apis\GovbrExchangeRequest;
use BrasilInterface\Apis\GovbrSession;
use Firebase\JWT\JWT;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

/** The gov.br login (govbr.R1 to R8) against a server on 127.0.0.1. */
final class GovbrTest extends TestCase
{
    private const VERIFIER = 'invented-verifier-0123456789-0123456789-abcdef';
    private const SECRETS = ['invented-secret', 'invented-code', self::VERIFIER, 'state-1', 'nonce-1', GovbrServer::CPF, 'eyJ'];
    private static GovbrServer $server;
    private static string|false $ignoreArgs;

    public static function setUpBeforeClass(): void
    {
        // Stack traces keep their arguments, so a secret in one is seen here.
        self::$ignoreArgs = ini_set('zend.exception_ignore_args', '0');
        self::$server = new GovbrServer();
    }

    public static function tearDownAfterClass(): void
    {
        self::$server->stop();
        ini_set('zend.exception_ignore_args', (string) self::$ignoreArgs);
    }

    protected function setUp(): void
    {
        self::$server->reset();
    }

    protected function tearDown(): void
    {
        JWT::$leeway = 0;
    }

    /** @param array<string, string> $change */
    private static function login(array $change = []): string
    {
        return Govbr::authorizationUrl(new GovbrAuthorizationRequest(...[
            'clientId' => GovbrServer::CLIENT,
            'redirectUri' => 'https://app.example/back?a=1&b=2',
            'state' => 'state-1',
            'nonce' => 'nonce-1',
            'codeVerifier' => self::VERIFIER,
            ...$change,
        ]));
    }

    /** @param array<string, string> $change */
    private static function request(array $change = []): GovbrExchangeRequest
    {
        return new GovbrExchangeRequest(...[
            'clientId' => GovbrServer::CLIENT,
            'clientSecret' => 'invented-secret',
            'redirectUri' => 'https://app.example/back',
            'code' => 'invented-code',
            'state' => 'state-1',
            'expectedState' => 'state-1',
            'expectedNonce' => 'nonce-1',
            'codeVerifier' => self::VERIFIER,
            'issuer' => self::$server->issuer,
            ...$change,
        ]);
    }

    /**
     * Kind, rule and field of the error, after a check that nothing secret is in it, in its causes, or in the arguments of the
     * package's calls in its stack trace (govbr.R8).
     *
     * @param \Closure(): mixed $run
     * @return array{ApiErrorKind, ?string, ?string}
     */
    private static function failure(\Closure $run): array
    {
        try {
            $run();
        } catch (BrasilInterfaceApiException $e) {
            self::assertNull($e->getPrevious());
            $args = [];
            foreach ($e->getTrace() as $frame) {
                $class = $frame['class'] ?? '';
                if (str_starts_with($class, 'BrasilInterface\Apis\\') && !str_contains($class, '\Tests\\')) {
                    $args[] = $frame['args'] ?? self::fail('the trace has no arguments');
                }
            }
            self::assertNotSame([], $args);
            self::assertHidden($e->getMessage() . var_export($args, true));

            return [$e->kind, $e->rule, $e->field];
        }
        self::fail('no error was raised');
    }

    private static function assertHidden(string $shown): void
    {
        foreach (self::SECRETS as $secret) {
            self::assertStringNotContainsString($secret, $shown);
        }
    }

    private static function assertTokenRefused(mixed $token): void
    {
        self::$server->serve($token);
        self::assertSame([ApiErrorKind::Upstream, 'govbr.R6', null], self::failure(static fn() => Govbr::exchangeCode(self::request())));
    }

    public function testTheProductionAddressHasTheChallengeAndNotTheVerifier(): void
    {
        $url = self::login();
        [$address, $query] = explode('?', $url, 2);
        self::assertSame('https://sso.acesso.gov.br/authorize', $address);
        parse_str($query, $fields);
        self::assertSame([
            'response_type' => 'code',
            'client_id' => GovbrServer::CLIENT,
            'scope' => 'openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken',
            'redirect_uri' => 'https://app.example/back?a=1&b=2',
            'nonce' => 'nonce-1',
            'state' => 'state-1',
            'code_challenge' => rtrim(strtr(base64_encode(hash('sha256', self::VERIFIER, true)), '+/', '-_'), '='),
            'code_challenge_method' => 'S256',
        ], $fields);
        self::assertStringNotContainsString(self::VERIFIER, $url);
    }

    public function testTheChallengeIsTheOneOfRfc7636AppendixB(): void
    {
        $url = self::login(['codeVerifier' => 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk']);
        self::assertStringContainsString('code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&', $url);
    }

    public function testAKnownIssuerIsTakenWithOrWithoutItsSlash(): void
    {
        foreach ([Govbr::STAGING_ISSUER, 'https://sso.staging.acesso.gov.br', 'http://127.0.0.1:8080'] as $issuer) {
            self::assertStringStartsWith(rtrim($issuer, '/') . '/authorize?', self::login(['issuer' => $issuer]));
        }
    }

    public function testAnyOtherIssuerIsRefused(): void
    {
        $issuers = [
            '', 'http://sso.acesso.gov.br/', 'https://sso.acesso.gov.br//', 'https://sso.acesso.gov.br.evil.example/',
            'https://user@sso.acesso.gov.br/', 'http://localhost:8080/', 'http://127.0.0.1/', 'http://127.0.0.1:0/',
            'http://127.0.0.1:65536/', 'http://127.0.0.1:8080@evil.example/', 'http://127.0.0.1:8080/x/', "http://127.0.0.1:8080/\n",
            'https://127.0.0.1:8080/',
        ];
        foreach ($issuers as $issuer) {
            self::assertSame([ApiErrorKind::InvalidArgument, 'govbr.R1', 'issuer'], self::failure(static fn() => self::login(['issuer' => $issuer])));
        }
    }

    public function testABadLoginArgumentNamesItsFieldAndRule(): void
    {
        $cases = [
            ['clientId', ' ', 'govbr.R2'],
            ['redirectUri', '', 'govbr.R2'],
            ['state', '', 'govbr.R2'],
            ['nonce', '', 'govbr.R2'],
            ['scope', 'email openid2', 'govbr.R2'],
            ['codeVerifier', '', 'govbr.R3'],
            ['codeVerifier', str_repeat('a', 42), 'govbr.R3'],
            ['codeVerifier', str_repeat('a', 129), 'govbr.R3'],
            ['codeVerifier', str_repeat('a', 43) . '+', 'govbr.R3'],
            ['codeVerifier', str_repeat('a', 43) . "\n", 'govbr.R3'],
        ];
        foreach ($cases as [$field, $value, $rule]) {
            self::assertSame([ApiErrorKind::InvalidArgument, $rule, $field], self::failure(static fn() => self::login([$field => $value])));
        }
    }

    public function testThePrintedFormOfARequestHidesItsSecrets(): void
    {
        $login = new GovbrAuthorizationRequest(GovbrServer::CLIENT, 'https://app.example/back', 'state-1', 'nonce-1', self::VERIFIER);
        foreach ([$login, self::request()] as $request) {
            ob_start();
            var_dump($request);
            $shown = ob_get_clean() . print_r($request, true);
            self::assertStringContainsString(GovbrServer::CLIENT, $shown);
            self::assertHidden($shown);
        }
    }

    public function testTheCodeIsSentOnceAndTheSessionSaysWhoLoggedIn(): void
    {
        $exp = time() + 60;
        self::$server->serve(self::$server->signed(self::$server->claims([
            'exp' => $exp,
            'nbf' => time() - 1,
            'azp' => GovbrServer::CLIENT,
            'aud' => ['another', GovbrServer::CLIENT],
            'name' => 'Pessoa Inventada',
            'email' => 'pessoa@example.com',
            'email_verified' => 'true',
            'amr' => ['passwd', 'captcha'],
            'reliability_info' => ['level' => 'gold'],
        ])));
        self::assertEquals(
            new GovbrSession(GovbrServer::CPF, self::$server->issuer, $exp, 'Pessoa Inventada', 'pessoa@example.com', true, ['passwd', 'captcha'], 'gold'),
            Govbr::exchangeCode(self::request(['issuer' => rtrim(self::$server->issuer, '/')])),
        );
        self::assertSame([
            ['POST /token', 'Basic ' . base64_encode(GovbrServer::CLIENT . ':invented-secret'), [
                'grant_type' => 'authorization_code',
                'code' => 'invented-code',
                'redirect_uri' => 'https://app.example/back',
                'code_verifier' => self::VERIFIER,
            ]],
            ['GET /jwk', null, []],
        ], self::$server->requests());
    }

    public function testAnOptionalClaimOfAnotherTypeIsNull(): void
    {
        $cases = [
            [[], null, null],
            [['email_verified' => false], false, null],
            [['email_verified' => 'false'], false, null],
            [['email_verified' => true], true, null],
            [['email_verified' => 1, 'name' => 1, 'amr' => [1], 'reliability_info' => null], null, null],
            [['amr' => 'passwd', 'reliability_info' => ['level' => 'silver']], null, 'silver'],
        ];
        foreach ($cases as [$change, $verified, $level]) {
            self::$server->serve(self::$server->signed(self::$server->claims($change)));
            $session = Govbr::exchangeCode(self::request());
            self::assertSame([$verified, $level, null, null], [$session->emailVerified, $session->level, $session->name, $session->amr]);
        }
    }

    public function testAKeyWithNoUseAndNoAlgIsTakenAmongOthers(): void
    {
        $key = self::$server->jwk();
        unset($key['use'], $key['alg']);
        self::$server->serveKeys([self::$server->jwk(self::$server->other, ['kid' => 'rsa2']), $key]);
        self::assertSame(GovbrServer::CPF, Govbr::exchangeCode(self::request())->sub);
    }

    public function testABadExchangeArgumentIsRefusedBeforeAnyRequest(): void
    {
        foreach (['clientId', 'clientSecret', 'redirectUri', 'code', 'state', 'expectedState', 'expectedNonce'] as $field) {
            self::assertSame([ApiErrorKind::InvalidArgument, 'govbr.R4', $field], self::failure(static fn() => Govbr::exchangeCode(self::request([$field => '']))));
        }
        self::assertSame([ApiErrorKind::InvalidArgument, 'govbr.R3', 'codeVerifier'], self::failure(static fn() => Govbr::exchangeCode(self::request(['codeVerifier' => '']))));
        self::assertSame([ApiErrorKind::InvalidArgument, 'C-NET-2', 'timeout'], self::failure(static fn() => Govbr::exchangeCode(self::request(), timeout: 0)));
        self::assertSame([ApiErrorKind::InvalidInput, 'govbr.R4', 'state'], self::failure(static fn() => Govbr::exchangeCode(self::request(['state' => 'state-2']))));
        self::assertSame([], self::$server->requests());
    }

    /** @return iterable<string, array{\Closure(GovbrServer): mixed}> */
    public static function badTokens(): iterable
    {
        $claims = [
            'wrong nonce' => ['nonce' => 'nonce-2'],
            'no nonce' => ['nonce' => []],
            'wrong audience' => ['aud' => 'another'],
            'audience list without the client' => ['aud' => ['another']],
            'no audience' => ['aud' => []],
            'wrong azp' => ['azp' => 'another'],
            'null azp' => ['azp' => null],
            'wrong issuer' => ['iss' => 'https://evil.example/'],
            'no issuer' => ['iss' => []],
            'no exp' => ['exp' => []],
            'exp as text' => ['exp' => '9999999999'],
            'nbf as text' => ['nbf' => '1'],
            'no sub' => ['sub' => []],
            'blank sub' => ['sub' => ' '],
            'sub as a number' => ['sub' => 191],
        ];
        foreach ($claims as $name => $change) {
            yield $name => [static fn(GovbrServer $s): string => $s->signed($s->claims($change))];
        }
        $headers = ['RS512' => ['alg' => 'RS512'], 'unknown kid' => ['kid' => 'rsa2'], 'no kid' => ['kid' => []], 'kid as a number' => ['kid' => 1], 'crit' => ['crit' => ['exp']]];
        foreach ($headers as $name => $change) {
            yield $name => [static fn(GovbrServer $s): string => $s->signed($s->claims(), $change)];
        }
        yield 'issuer without its slash' => [static fn(GovbrServer $s): string => $s->signed($s->claims(['iss' => rtrim($s->issuer, '/')]))];
        yield 'expired' => [static fn(GovbrServer $s): string => $s->signed($s->claims(['exp' => time() - 1]))];
        yield 'not valid yet' => [static fn(GovbrServer $s): string => $s->signed($s->claims(['nbf' => time() + 60]))];
        yield 'alg none' => [static fn(GovbrServer $s): string => GovbrServer::unsigned($s->claims(), ['alg' => 'none']) . '.'];
        yield 'HS256 with the public key as the secret' => [static function (GovbrServer $s): string {
            $input = GovbrServer::unsigned($s->claims(), ['alg' => 'HS256']);

            return $input . '.' . JWT::urlsafeB64Encode(hash_hmac('sha256', $input, $s->publicPem(), true));
        }];
        yield 'another key' => [static fn(GovbrServer $s): string => $s->signed($s->claims(), [], $s->other)];
        yield 'a key inside the token' => [static fn(GovbrServer $s): string => $s->signed($s->claims(), ['jwk' => $s->jwk($s->other)], $s->other)];
        yield 'a key address inside the token' => [static fn(GovbrServer $s): string => $s->signed($s->claims(), ['jku' => "{$s->issuer}evil", 'x5u' => "{$s->issuer}evil"], $s->other)];
        yield 'changed claims' => [static function (GovbrServer $s): string {
            [$head, , $signature] = explode('.', $s->signed($s->claims())) + ['', '', ''];

            return "{$head}." . JWT::urlsafeB64Encode((string) json_encode($s->claims(['sub' => '00000000272']))) . ".{$signature}";
        }];
        yield 'no signature' => [static fn(GovbrServer $s): string => GovbrServer::unsigned($s->claims()) . '.'];
        yield 'not a token' => [static fn(): string => 'x'];
        yield 'empty text' => [static fn(): string => ''];
    }

    /** @param \Closure(GovbrServer): mixed $token */
    #[DataProvider('badTokens')]
    public function testABadTokenIsRefused(\Closure $token): void
    {
        self::assertTokenRefused($token(self::$server));
        self::assertCount(2, self::$server->requests());
    }

    /** The library has one tolerance for the whole process. It does not reach this check. */
    public function testATokenFromAClockAheadIsTaken(): void
    {
        self::$server->serve(self::$server->signed(self::$server->claims(['iat' => time() + 5])));
        self::assertSame('00000000191', Govbr::exchangeCode(self::request())->sub);
    }

    public function testTheGlobalToleranceOfTheLibraryIsNotUsed(): void
    {
        JWT::$leeway = 3600;
        self::assertTokenRefused(self::$server->signed(self::$server->claims(['exp' => time() - 1])));
        self::assertTokenRefused(self::$server->signed(self::$server->claims(['nbf' => time() + 60])));
    }

    public function testAKeyThatIsNotForThisUseIsRefused(): void
    {
        $token = self::$server->signed(self::$server->claims());
        foreach ([['use' => 'enc'], ['alg' => 'RS512'], ['kty' => 'EC'], ['n' => '']] as $change) {
            self::$server->serveKeys([self::$server->jwk(null, $change)]);
            self::assertTokenRefused($token);
        }
        self::$server->serveKeys([self::$server->jwk(), self::$server->jwk()]);
        self::assertTokenRefused($token);
        self::$server->reply('jwk', 200, '{"keys":[1]}');
        self::assertTokenRefused($token);
        self::$server->reply('jwk', 200, '{}');
        self::assertTokenRefused($token);
    }

    public function testAnRsaKeyUnder2048BitsIsRefused(): void
    {
        $weak = GovbrServer::newKey(1024);
        self::$server->serveKeys([self::$server->jwk($weak)]);
        self::assertTokenRefused(self::$server->signed(self::$server->claims(), [], $weak));
    }

    /** With the exponent 1, the padded hash is its own signature. */
    public function testAnRsaKeyWhoseExponentIs1IsRefused(): void
    {
        $input = GovbrServer::unsigned(self::$server->claims());
        $padded = hex2bin('0001' . str_repeat('ff', 202) . '003031300d060960864801650304020105000420' . hash('sha256', $input));
        self::$server->serveKeys([self::$server->jwk(null, ['e' => 'AQ'])]);
        self::assertTokenRefused($input . '.' . JWT::urlsafeB64Encode((string) $padded));
    }

    public function testAStatusOfTheTokenAddressIsMappedWithNoRetryAndNoRedirect(): void
    {
        $cases = [
            [400, ApiErrorKind::InvalidInput, 'govbr.R5', 'code'],
            [401, ApiErrorKind::Auth, 'govbr.R5', null],
            [403, ApiErrorKind::Auth, 'govbr.R5', null],
            [404, ApiErrorKind::Upstream, 'govbr.R5', null],
            [429, ApiErrorKind::RateLimited, 'C-ERR-2', null],
            [503, ApiErrorKind::Upstream, 'govbr.R5', null],
            [307, ApiErrorKind::Upstream, 'govbr.R5', null],
        ];
        foreach ($cases as [$status, $kind, $rule, $field]) {
            self::$server->reset();
            self::$server->reply('token', $status, '');
            self::assertSame([$kind, $rule, $field], self::failure(static fn() => Govbr::exchangeCode(self::request())));
            self::assertCount(1, self::$server->requests());
        }
    }

    public function testATokenReplyOfTheWrongShapeIsUpstream(): void
    {
        $lone = '{"id_token":"x","y":"\ud800"}'; // DEC-801
        $deep = '{"id_token":"x","y":' . \str_repeat('[', 100) . \str_repeat(']', 100) . '}'; // DEC-800
        foreach (['', 'null', '[]', '{}', '{"id_token":1}', $lone, $deep] as $body) {
            self::$server->reply('token', 200, $body);
            self::assertSame([ApiErrorKind::Upstream, 'govbr.R5', null], self::failure(static fn() => Govbr::exchangeCode(self::request())));
        }
    }

    public function testAReplyOver1MibIsUpstreamAndOneOfExactly1MibIsRead(): void
    {
        $keys = json_encode(['keys' => [self::$server->jwk()]], JSON_THROW_ON_ERROR);
        self::$server->reply('jwk', 200, str_pad($keys, 1048576));
        self::assertSame(GovbrServer::CPF, Govbr::exchangeCode(self::request())->sub);
        foreach (['jwk', 'token'] as $address) {
            self::$server->reply($address, 200, str_pad($keys, 1048577));
            self::assertSame([ApiErrorKind::Upstream, 'C-ERR-2', null], self::failure(static fn() => Govbr::exchangeCode(self::request())));
        }
    }

    public function testAFailedKeyAddressIsUpstreamAndAClosedPortIsNetwork(): void
    {
        self::$server->reply('jwk', 500, '');
        self::assertSame([ApiErrorKind::Upstream, 'govbr.R5', null], self::failure(static fn() => Govbr::exchangeCode(self::request())));
        $closed = self::request(['issuer' => 'http://127.0.0.1:1/']);
        self::assertSame([ApiErrorKind::Network, 'C-ERR-2', null], self::failure(static fn() => Govbr::exchangeCode($closed)));
    }
}
