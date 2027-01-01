using System.Diagnostics.Tracing;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using Microsoft.IdentityModel.Logging;
using Microsoft.IdentityModel.Tokens;
using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>The gov.br login (govbr.R1 to R8) against a server on 127.0.0.1.</summary>
public sealed class GovbrTests : IDisposable
{
    private const string Verifier = "invented-verifier-0123456789-0123456789-abcdef";
    private static readonly string[] Secrets = ["invented-secret", "invented-code", Verifier, "state-1", "nonce-1", GovbrServer.Cpf, "eyJ"];
    private readonly GovbrServer _server = new();

    public void Dispose() => _server.Dispose();

    private static GovbrAuthorizationRequest Login() => new()
    {
        ClientId = GovbrServer.ClientId,
        RedirectUri = new Uri("https://app.example/back?a=1&b=2"),
        State = "state-1",
        Nonce = "nonce-1",
        CodeVerifier = Verifier,
    };

    private GovbrExchangeRequest Exchange() => new()
    {
        ClientId = GovbrServer.ClientId,
        ClientSecret = "invented-secret",
        RedirectUri = new Uri("https://app.example/back"),
        Code = "invented-code",
        State = "state-1",
        ExpectedState = "state-1",
        ExpectedNonce = "nonce-1",
        CodeVerifier = Verifier,
        Issuer = _server.Issuer,
    };

    /// <summary>Kind, rule and field of the error, after a check that nothing secret is in it or in its cause (govbr.R8).</summary>
    private static async Task<(ApiErrorKind, string?, string?)> FailureAsync(Func<Task> run)
    {
        BrasilInterfaceApiException error = await Assert.ThrowsAsync<BrasilInterfaceApiException>(run).ConfigureAwait(true);
        string shown = error.ToString();
        Assert.DoesNotContain(Secrets, secret => shown.Contains(secret, StringComparison.Ordinal));
        return (error.Kind, error.Rule, error.Field);
    }

    private Task<(ApiErrorKind, string?, string?)> ExchangeFailureAsync() => FailureAsync(() => Govbr.ExchangeCodeAsync(Exchange()));

    private static Task<(ApiErrorKind, string?, string?)> UrlFailureAsync(GovbrAuthorizationRequest request) =>
        FailureAsync(() => Task.FromResult(Govbr.AuthorizationUrl(request)));

    private static Dictionary<string, string> Fields(string form) =>
        form.Split('&').Select(part => part.Split('=')).ToDictionary(part => part[0], part => Uri.UnescapeDataString(part[1]));

    [Fact]
    public void TheProductionAddressHasTheChallengeAndNotTheVerifier()
    {
        Uri url = Govbr.AuthorizationUrl(Login());
        Assert.Equal("https://sso.acesso.gov.br/authorize", url.GetLeftPart(UriPartial.Path));
        Assert.Equal(
            new Dictionary<string, string>
            {
                ["response_type"] = "code",
                ["client_id"] = GovbrServer.ClientId,
                ["scope"] = "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken",
                ["redirect_uri"] = "https://app.example/back?a=1&b=2",
                ["nonce"] = "nonce-1",
                ["state"] = "state-1",
                ["code_challenge"] = Base64UrlEncoder.Encode(SHA256.HashData(Encoding.ASCII.GetBytes(Verifier))),
                ["code_challenge_method"] = "S256",
            },
            Fields(url.Query[1..]));
        Assert.DoesNotContain(Verifier, url.AbsoluteUri, StringComparison.Ordinal);
    }

    [Fact]
    public void TheChallengeIsTheOneOfRfc7636AppendixB()
    {
        Uri url = Govbr.AuthorizationUrl(Login() with { CodeVerifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk" });
        Assert.Contains("code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&", url.AbsoluteUri, StringComparison.Ordinal);
    }

    [Theory]
    [InlineData(Govbr.StagingIssuer, "https://sso.staging.acesso.gov.br/authorize?")]
    [InlineData("https://sso.staging.acesso.gov.br", "https://sso.staging.acesso.gov.br/authorize?")]
    [InlineData("http://127.0.0.1:8080", "http://127.0.0.1:8080/authorize?")]
    public void AKnownIssuerIsTakenWithOrWithoutItsSlash(string issuer, string start) =>
        Assert.StartsWith(start, Govbr.AuthorizationUrl(Login() with { Issuer = issuer }).AbsoluteUri, StringComparison.Ordinal);

    [Theory]
    [InlineData("")]
    [InlineData("http://sso.acesso.gov.br/")]
    [InlineData("https://sso.acesso.gov.br//")]
    [InlineData("https://sso.acesso.gov.br.evil.example/")]
    [InlineData("https://user@sso.acesso.gov.br/")]
    [InlineData("http://localhost:8080/")]
    [InlineData("http://127.0.0.1/")]
    [InlineData("http://127.0.0.1:0/")]
    [InlineData("http://127.0.0.1:65536/")]
    [InlineData("http://127.0.0.1:8080@evil.example/")]
    [InlineData("http://127.0.0.1:8080/x/")]
    [InlineData("http://127.0.0.1:8080/\n")]
    [InlineData("https://127.0.0.1:8080/")]
    public async Task AnyOtherIssuerIsRefused(string issuer) =>
        Assert.Equal((ApiErrorKind.InvalidArgument, "govbr.R1", "issuer"), await UrlFailureAsync(Login() with { Issuer = issuer }));

    [Fact]
    public async Task ABadLoginArgumentNamesItsFieldAndRule()
    {
        (GovbrAuthorizationRequest Request, string Rule, string Field)[] cases =
        [
            (null!, "govbr.R2", "request"),
            (Login() with { ClientId = " " }, "govbr.R2", "clientId"),
            (Login() with { RedirectUri = new Uri("", UriKind.Relative) }, "govbr.R2", "redirectUri"),
            (Login() with { RedirectUri = null! }, "govbr.R2", "redirectUri"),
            (Login() with { State = "" }, "govbr.R2", "state"),
            (Login() with { Nonce = null! }, "govbr.R2", "nonce"),
            (Login() with { Scope = "email openid2" }, "govbr.R2", "scope"),
            (Login() with { CodeVerifier = null! }, "govbr.R3", "codeVerifier"),
            (Login() with { CodeVerifier = new string('a', 42) }, "govbr.R3", "codeVerifier"),
            (Login() with { CodeVerifier = new string('a', 129) }, "govbr.R3", "codeVerifier"),
            (Login() with { CodeVerifier = new string('a', 43) + "+" }, "govbr.R3", "codeVerifier"),
            (Login() with { CodeVerifier = new string('a', 43) + "\n" }, "govbr.R3", "codeVerifier"),
        ];
        foreach ((GovbrAuthorizationRequest request, string rule, string field) in cases)
        {
            Assert.Equal((ApiErrorKind.InvalidArgument, rule, field), await UrlFailureAsync(request));
        }
    }

    [Fact]
    public void ThePrintedFormOfARequestHidesItsSecrets()
    {
        string shown = $"{Login()} {Exchange()}";
        Assert.Contains(GovbrServer.ClientId, shown, StringComparison.Ordinal);
        Assert.DoesNotContain(Secrets, secret => shown.Contains(secret, StringComparison.Ordinal));
    }

    [Fact]
    public async Task TheCodeIsSentOnceAndTheSessionSaysWhoLoggedIn()
    {
        long exp = GovbrServer.Now + 60;
        _server.Serve(GovbrServer.Signed(_server.Claims(
            ("exp", $"{exp}"),
            ("nbf", $"{GovbrServer.Now - 1}"),
            ("azp", $"\"{GovbrServer.ClientId}\""),
            ("aud", $"[\"another\",\"{GovbrServer.ClientId}\"]"),
            ("name", "\"Pessoa Inventada\""),
            ("email", "\"pessoa@example.com\""),
            ("email_verified", "\"true\""),
            ("amr", "[\"passwd\",\"captcha\"]"),
            ("reliability_info", "{\"level\":\"gold\"}"))));
        GovbrSession session = await Govbr.ExchangeCodeAsync(Exchange() with { Issuer = _server.Issuer[..^1] });
        Assert.Equal(["passwd", "captcha"], session.Amr!);
        Assert.Equal(
            (GovbrServer.Cpf, _server.Issuer, exp, "Pessoa Inventada", "pessoa@example.com", true, "gold"),
            (session.Sub, session.Issuer, session.ExpiresAt, session.Name, session.Email, session.EmailVerified, session.Level));

        string[] requests = [.. _server.Requests];
        Assert.Equal(["POST /token HTTP/1.1", "GET /jwk HTTP/1.1"], requests.Select(request => request.Split("\r\n")[0]));
        string basic = Convert.ToBase64String(Encoding.UTF8.GetBytes($"{GovbrServer.ClientId}:invented-secret"));
        Assert.Contains($"\r\nAuthorization: Basic {basic}\r\n", requests[0], StringComparison.Ordinal);
        Assert.Contains("\r\nContent-Type: application/x-www-form-urlencoded\r\n", requests[0], StringComparison.Ordinal);
        Assert.DoesNotContain("Authorization", requests[1], StringComparison.Ordinal);
        Assert.Equal(
            new Dictionary<string, string>
            {
                ["grant_type"] = "authorization_code",
                ["code"] = "invented-code",
                ["redirect_uri"] = "https://app.example/back",
                ["code_verifier"] = Verifier,
            },
            Fields(requests[0].Split("\r\n\r\n")[1]));
    }

    [Theory]
    [InlineData("name", "null", null, null)]
    [InlineData("email_verified", "false", false, null)]
    [InlineData("email_verified", "\"false\"", false, null)]
    [InlineData("email_verified", "true", true, null)]
    [InlineData("email_verified", "1", null, null)]
    [InlineData("name", "1", null, null)]
    [InlineData("amr", "[1]", null, null)]
    [InlineData("amr", "\"passwd\"", null, null)]
    [InlineData("reliability_info", "null", null, null)]
    [InlineData("reliability_info", "{}", null, null)]
    [InlineData("reliability_info", "{\"level\":\"silver\"}", null, "silver")]
    public async Task AnOptionalClaimOfAnotherTypeIsNull(string claim, string json, bool? verified, string? level)
    {
        _server.Serve(GovbrServer.Signed(_server.Claims((claim, json))));
        GovbrSession session = await Govbr.ExchangeCodeAsync(Exchange());
        Assert.Equal((verified, level, null, null), (session.EmailVerified, session.Level, session.Name, session.Amr));
    }

    [Fact]
    public async Task AKeyWithNoUseAndNoAlgIsTakenAmongOthers()
    {
        JsonObject key = GovbrServer.Jwk(GovbrServer.Key);
        key.Remove("use");
        key.Remove("alg");
        JsonObject other = GovbrServer.Jwk(GovbrServer.Other);
        other["kid"] = "rsa2";
        _server.Keys(other, key);
        Assert.Equal(GovbrServer.Cpf, (await Govbr.ExchangeCodeAsync(Exchange())).Sub);
    }

    [Fact]
    public async Task ABadExchangeArgumentIsRefusedBeforeAnyRequest()
    {
        (GovbrExchangeRequest Request, string Rule, string Field)[] cases =
        [
            (null!, "govbr.R4", "request"),
            (Exchange() with { ClientId = "" }, "govbr.R4", "clientId"),
            (Exchange() with { ClientSecret = "" }, "govbr.R4", "clientSecret"),
            (Exchange() with { RedirectUri = null! }, "govbr.R4", "redirectUri"),
            (Exchange() with { Code = "" }, "govbr.R4", "code"),
            (Exchange() with { State = "" }, "govbr.R4", "state"),
            (Exchange() with { ExpectedState = "" }, "govbr.R4", "expectedState"),
            (Exchange() with { ExpectedNonce = "" }, "govbr.R4", "expectedNonce"),
            (Exchange() with { CodeVerifier = "" }, "govbr.R3", "codeVerifier"),
            (Exchange() with { Issuer = "https://evil.example/" }, "govbr.R1", "issuer"),
        ];
        foreach ((GovbrExchangeRequest request, string rule, string field) in cases)
        {
            Assert.Equal((ApiErrorKind.InvalidArgument, rule, field), await FailureAsync(() => Govbr.ExchangeCodeAsync(request)));
        }

        Assert.Equal((ApiErrorKind.InvalidInput, "govbr.R4", "state"), await FailureAsync(() => Govbr.ExchangeCodeAsync(Exchange() with { State = "state-2" })));
        Assert.Equal(
            (ApiErrorKind.InvalidArgument, "C-NET-2", "timeout"),
            await FailureAsync(() => Govbr.ExchangeCodeAsync(Exchange(), new ClientOptions { Timeout = TimeSpan.Zero })));
        Assert.Equal(
            (ApiErrorKind.InvalidArgument, "govbr.R1", "baseUrl"),
            await FailureAsync(() => Govbr.ExchangeCodeAsync(Exchange(), new ClientOptions { BaseUrl = new Uri("https://evil.example/") })));
        Assert.Empty(_server.Requests);
    }

    /// <summary>Tokens with one wrong claim, as JSON text; null takes the claim out.</summary>
    [Theory]
    [InlineData("nonce", "\"nonce-2\"")]
    [InlineData("nonce", null)]
    [InlineData("aud", "\"another\"")]
    [InlineData("aud", "[\"another\"]")]
    [InlineData("aud", "\"test-client.example/\"")]
    [InlineData("aud", null)]
    [InlineData("azp", "\"another\"")]
    [InlineData("azp", "null")]
    [InlineData("iss", "\"https://evil.example/\"")]
    [InlineData("iss", null)]
    [InlineData("exp", null)]
    [InlineData("exp", "\"9999999999\"")]
    [InlineData("nbf", "\"1\"")]
    [InlineData("sub", null)]
    [InlineData("sub", "\" \"")]
    [InlineData("sub", "191")]
    [InlineData("sub", "\"\\ud800\"")]
    public async Task ATokenWithAWrongClaimIsRefused(string claim, string? json)
    {
        _server.Serve(GovbrServer.Signed(_server.Claims((claim, json))));
        Assert.Equal((ApiErrorKind.Upstream, "govbr.R6", null), await ExchangeFailureAsync());
    }

    /// <summary>The library allows 5 minutes by default; the rule allows none.</summary>
    [Fact]
    public async Task ATokenOutOfItsTimeOrWithAnIssuerWithoutItsSlashIsRefused()
    {
        foreach ((string claim, string json) in new[] { ("exp", $"{GovbrServer.Now - 1}"), ("nbf", $"{GovbrServer.Now + 30}"), ("iss", $"\"{_server.Issuer[..^1]}\"") })
        {
            _server.Serve(GovbrServer.Signed(_server.Claims((claim, json))));
            Assert.Equal((ApiErrorKind.Upstream, "govbr.R6", null), await ExchangeFailureAsync());
        }
    }

    [Theory]
    [InlineData("alg", "\"RS512\"")]
    [InlineData("kid", "\"rsa2\"")]
    [InlineData("kid", "\"RSA1\"")]
    [InlineData("kid", null)]
    [InlineData("kid", "1")]
    [InlineData("crit", "[\"exp\"]")]
    public async Task ATokenWithAWrongHeaderIsRefused(string name, string? json)
    {
        _server.Serve(GovbrServer.Signed(_server.Claims(), GovbrServer.Header((name, json))));
        Assert.Equal((ApiErrorKind.Upstream, "govbr.R6", null), await ExchangeFailureAsync());
    }

    [Fact]
    public async Task ATokenThatTheKeyOfGovbrDidNotSignIsRefused()
    {
        string claims = _server.Claims();
        string[] good = GovbrServer.Signed(claims).Split('.');
        string none = $"{Base64UrlEncoder.Encode(GovbrServer.Header(("alg", "\"none\"")))}.{good[1]}";
        string secret = $"{Base64UrlEncoder.Encode(GovbrServer.Header(("alg", "\"HS256\"")))}.{good[1]}";
        byte[] pem = Encoding.ASCII.GetBytes(GovbrServer.Key.ExportSubjectPublicKeyInfoPem());
        string embedded = GovbrServer.Header(("jwk", GovbrServer.Jwk(GovbrServer.Other).ToJsonString()));
        string addressed = GovbrServer.Header(("jku", $"\"{_server.Issuer}evil\""), ("x5u", $"\"{_server.Issuer}evil\""));
        string[] tokens =
        [
            $"{none}.",
            $"{secret}.{Base64UrlEncoder.Encode(HMACSHA256.HashData(pem, Encoding.ASCII.GetBytes(secret)))}",
            GovbrServer.Signed(claims, key: GovbrServer.Other),
            GovbrServer.Signed(claims, embedded, GovbrServer.Other),
            GovbrServer.Signed(claims, addressed, GovbrServer.Other),
            $"{good[0]}.{Base64UrlEncoder.Encode(_server.Claims(("sub", "\"00000000272\"")))}.{good[2]}",
            $"{good[0]}.{good[1]}.",
            GovbrServer.Signed(claims + "x"),
            "x",
            "",
        ];
        foreach (string token in tokens)
        {
            _server.Serve(token);
            Assert.Equal((ApiErrorKind.Upstream, "govbr.R6", null), await ExchangeFailureAsync());
        }

        Assert.DoesNotContain(_server.Requests, request => request.Contains("evil", StringComparison.Ordinal));
    }

    [Theory]
    [InlineData("use", "enc")]
    [InlineData("alg", "RS512")]
    [InlineData("kty", "EC")]
    [InlineData("n", "")]
    public async Task AKeyThatIsNotForThisUseIsRefused(string field, string value)
    {
        JsonObject key = GovbrServer.Jwk(GovbrServer.Key);
        key[field] = value;
        _server.Keys(key);
        Assert.Equal((ApiErrorKind.Upstream, "govbr.R6", null), await ExchangeFailureAsync());
    }

    /// <summary>With the exponent 1, the padded hash is its own signature.</summary>
    [Fact]
    public async Task AKeyWithTheExponent1IsRefused()
    {
        string input = GovbrServer.Signed(_server.Claims());
        input = input[..input.LastIndexOf('.')];
        string padded = "0001" + new string('F', 404) + "003031300D060960864801650304020105000420" + Convert.ToHexString(SHA256.HashData(Encoding.ASCII.GetBytes(input)));
        _server.Serve($"{input}.{Base64UrlEncoder.Encode(Convert.FromHexString(padded))}");
        JsonObject key = GovbrServer.Jwk(GovbrServer.Key);
        key["e"] = "AQ";
        _server.Keys(key);
        Assert.Equal((ApiErrorKind.Upstream, "govbr.R6", null), await ExchangeFailureAsync());
    }

    [Fact]
    public async Task AKeyUnder2048BitsTwoKeysOfOneNameOrNoKeyListIsRefused()
    {
        _server.Keys(GovbrServer.Jwk(GovbrServer.Key), GovbrServer.Jwk(GovbrServer.Key));
        Assert.Equal((ApiErrorKind.Upstream, "govbr.R6", null), await ExchangeFailureAsync());
        _server.JwkReply = (200, "{}", "");
        Assert.Equal((ApiErrorKind.Upstream, "govbr.R6", null), await ExchangeFailureAsync());
        using var weak = RSA.Create(1024);
        _server.Serve(GovbrServer.Signed(_server.Claims(), key: weak));
        _server.Keys(GovbrServer.Jwk(weak));
        Assert.Equal((ApiErrorKind.Upstream, "govbr.R6", null), await ExchangeFailureAsync());
    }

    [Theory]
    [InlineData(400, ApiErrorKind.InvalidInput, "govbr.R5", "code")]
    [InlineData(401, ApiErrorKind.Auth, "govbr.R5", null)]
    [InlineData(403, ApiErrorKind.Auth, "govbr.R5", null)]
    [InlineData(404, ApiErrorKind.Upstream, "govbr.R5", null)]
    [InlineData(429, ApiErrorKind.RateLimited, "C-ERR-2", null)]
    [InlineData(503, ApiErrorKind.Upstream, "govbr.R5", null)]
    [InlineData(307, ApiErrorKind.Upstream, "govbr.R5", null)]
    public async Task AStatusOfTheTokenAddressIsMappedWithNoRetryAndNoRedirect(int status, ApiErrorKind kind, string rule, string? field)
    {
        _server.TokenReply = (status, "", $"Location: {_server.Issuer}elsewhere\r\n");
        Assert.Equal((kind, rule, field), await ExchangeFailureAsync());
        Assert.Single(_server.Requests);
    }

    [Theory]
    [InlineData("")]
    [InlineData("null")]
    [InlineData("[]")]
    [InlineData("{}")]
    [InlineData("{\"id_token\":1}")]
    [InlineData("{\"id_token\":\"\\ud800\"}")]
    public async Task ATokenReplyOfTheWrongShapeIsUpstream(string body)
    {
        _server.TokenReply = (200, body, "");
        Assert.Equal((ApiErrorKind.Upstream, "govbr.R5", null), await ExchangeFailureAsync());
    }

    [Fact]
    public async Task AReplyOver1MiBIsUpstreamAndOneOfExactly1MiBIsRead()
    {
        string body = _server.JwkReply.Body;
        _server.JwkReply = (200, body.PadRight(1024 * 1024), "");
        Assert.Equal(GovbrServer.Cpf, (await Govbr.ExchangeCodeAsync(Exchange())).Sub);
        _server.JwkReply = (200, body.PadRight((1024 * 1024) + 1), "");
        Assert.Equal((ApiErrorKind.Upstream, "C-ERR-2", null), await ExchangeFailureAsync());
        _server.TokenReply = _server.JwkReply;
        Assert.Equal((ApiErrorKind.Upstream, "C-ERR-2", null), await ExchangeFailureAsync());
    }

    [Fact]
    public async Task AFailedKeyAddressIsUpstreamAndAClosedPortIsNetwork()
    {
        _server.JwkReply = (500, "", "");
        Assert.Equal((ApiErrorKind.Upstream, "govbr.R5", null), await ExchangeFailureAsync());
        Assert.Equal(
            (ApiErrorKind.Network, "C-ERR-2", null),
            await FailureAsync(() => Govbr.ExchangeCodeAsync(Exchange() with { Issuer = "http://127.0.0.1:1/" })));
    }

    /// <summary>.NET quotes a bad reply line in its own error (govbr.R8).</summary>
    [Theory]
    [InlineData("invented-code eyJ\r\n\r\n")]
    [InlineData("HTTP/1.1 200 OK\r\ninvented-code eyJ\r\n\r\n")]
    public async Task AMalformedReplyIsNotInTheError(string raw)
    {
        _server.Raw = raw;
        Assert.Equal((ApiErrorKind.Network, "C-ERR-2", null), await ExchangeFailureAsync());
    }

    /// <summary>With every log of the library on, no token, claim or secret is in them (govbr.R8).</summary>
    [Fact]
    public async Task TheLogsOfTheLibraryShowNoTokenAndNoClaim()
    {
        Assert.False(IdentityModelEventSource.ShowPII);
        using var log = new LibraryLog();
        await Govbr.ExchangeCodeAsync(Exchange());
        _server.Serve(GovbrServer.Signed(_server.Claims(("aud", "\"invented-code\""), ("iss", "\"nonce-1\""))));
        await ExchangeFailureAsync();
        _server.Serve(GovbrServer.Signed(_server.Claims(), key: GovbrServer.Other));
        await ExchangeFailureAsync();
        Assert.NotEmpty(log.Lines);
        Assert.DoesNotContain(log.Lines, line => Secrets.Any(secret => line.Contains(secret, StringComparison.Ordinal)));
    }

    private sealed class LibraryLog : EventListener
    {
        internal LibraryLog() => EnableEvents(IdentityModelEventSource.Logger, EventLevel.Verbose);

        internal List<string> Lines { get; } = [];

        protected override void OnEventWritten(EventWrittenEventArgs eventData) => Lines.Add(string.Join(' ', eventData.Payload ?? new([])));
    }
}
