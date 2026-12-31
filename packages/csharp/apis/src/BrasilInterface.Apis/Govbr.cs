using System.Globalization;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

namespace BrasilInterface.Apis;

/// <summary>gov.br Login Único, for public bodies only: a production credential needs an official government domain (govbr.R1 to R8).</summary>
public static class Govbr
{
    /// <summary>The issuer of real logins.</summary>
    public const string ProductionIssuer = "https://sso.acesso.gov.br/";

    /// <summary>The issuer of the gov.br test environment.</summary>
    public const string StagingIssuer = "https://sso.staging.acesso.gov.br/";

    /// <summary>The scope of a request that gives none.</summary>
    public const string DefaultScope = "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken";

    private const int MinKeyBits = 2048;
    private static readonly Regex LocalIssuer = new(@"\Ahttp://127\.0\.0\.1:(?<port>[1-9][0-9]{0,4})/\z", RegexOptions.CultureInvariant);
    private static readonly Regex Verifier = new(@"\A[A-Za-z0-9\-._~]{43,128}\z", RegexOptions.CultureInvariant);

    /// <summary>The address of the gov.br login page, with PKCE (govbr.R2, govbr.R3).</summary>
    public static Uri AuthorizationUrl(GovbrAuthorizationRequest request)
    {
        const string fn = "govbr.authorizationUrl";
        if (request is null)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "request", "govbr.R2", "request is required");
        }

        string root = IssuerOf(fn, request.Issuer);
        string scope = request.Scope ?? DefaultScope;
        string? redirectUri = request.RedirectUri?.OriginalString;
        RequireText(fn, "govbr.R2", ("clientId", request.ClientId), ("redirectUri", redirectUri), ("state", request.State), ("nonce", request.Nonce), ("scope", scope));
        if (!scope.Split(' ').Contains("openid"))
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "scope", "govbr.R2", "scope must include openid");
        }

        RequireVerifier(fn, request.CodeVerifier);
        string challenge = Base64UrlEncoder.Encode(SHA256.HashData(Encoding.ASCII.GetBytes(request.CodeVerifier)));
        (string Name, string Value)[] query =
        [
            ("response_type", "code"),
            ("client_id", request.ClientId),
            ("scope", scope),
            ("redirect_uri", redirectUri!),
            ("nonce", request.Nonce),
            ("state", request.State),
            ("code_challenge", challenge),
            ("code_challenge_method", "S256"),
        ];
        return new Uri($"{root}authorize?{string.Join('&', query.Select(part => $"{part.Name}={Uri.EscapeDataString(part.Value)}"))}");
    }

    /// <summary>Trades the code for the ID token (govbr.R5), checks the token (govbr.R6) and returns who logged in. The options take a Timeout and a UserAgent; a BaseUrl is refused, as the issuer says where the secret goes.</summary>
    public static async Task<GovbrSession> ExchangeCodeAsync(GovbrExchangeRequest request, ClientOptions? options = null, CancellationToken cancellationToken = default)
    {
        const string fn = "govbr.exchangeCode";
        if (request is null)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "request", "govbr.R4", "request is required");
        }

        string root = IssuerOf(fn, request.Issuer);
        string? redirectUri = request.RedirectUri?.OriginalString;
        RequireText(
            fn,
            "govbr.R4",
            ("clientId", request.ClientId),
            ("clientSecret", request.ClientSecret),
            ("redirectUri", redirectUri),
            ("code", request.Code),
            ("state", request.State),
            ("expectedState", request.ExpectedState),
            ("expectedNonce", request.ExpectedNonce));
        RequireVerifier(fn, request.CodeVerifier);
        if (options?.BaseUrl is not null)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "baseUrl", "govbr.R1", "baseUrl is not an option here: use the issuer");
        }

        Client client = Http.ClientOf(fn, root, options);
        if (request.State != request.ExpectedState)
        {
            throw BrasilInterfaceApiException.BadInput(fn, "state", "govbr.R4", "state is not the one of this session");
        }

        using var form = new FormUrlEncodedContent(new Dictionary<string, string>
        {
            ["grant_type"] = "authorization_code",
            ["code"] = request.Code,
            ["redirect_uri"] = redirectUri!,
            ["code_verifier"] = request.CodeVerifier,
        });
        var basic = new AuthenticationHeaderValue("Basic", Convert.ToBase64String(Encoding.UTF8.GetBytes($"{request.ClientId}:{request.ClientSecret}")));
        Reply reply = await Http.SendAsync(Http.Shared, client, "/token", cancellationToken, Http.Mebibyte, form, basic, secret: true).ConfigureAwait(false);
        if (reply.Status == 400)
        {
            throw BrasilInterfaceApiException.BadInput(fn, "code", "govbr.R5", "gov.br refused the code");
        }

        if (reply.Status is 401 or 403)
        {
            throw new BrasilInterfaceApiException(ApiErrorKind.Auth, fn, "govbr.R5", $"{fn}: HTTP {reply.Status}");
        }

        string token = TextOf(ObjectOf(fn, reply), "id_token") ?? throw Rejected(fn, "govbr.R5", "the reply has no id_token");
        Reply keys = await Http.SendAsync(Http.Shared, client, "/jwk", cancellationToken, Http.Mebibyte, secret: true).ConfigureAwait(false);
        JsonElement keySet = ObjectOf(fn, keys);
        return await SessionOfAsync(token, keySet, root, request).ConfigureAwait(false) ?? throw Rejected(fn, "govbr.R6", "the id_token did not pass the checks");
    }

    private static BrasilInterfaceApiException Rejected(string fn, string rule, string what) =>
        new(ApiErrorKind.Upstream, fn, rule, $"{fn}: {what}");

    private static void RequireText(string fn, string rule, params (string Field, string? Value)[] values)
    {
        foreach ((string field, string? value) in values)
        {
            if (Text.Trimmed(value).Length == 0)
            {
                throw BrasilInterfaceApiException.BadArgument(fn, field, rule, $"{field} must be text that is not blank");
            }
        }
    }

    private static void RequireVerifier(string fn, string? verifier)
    {
        if (verifier is null || !Verifier.IsMatch(verifier))
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "codeVerifier", "govbr.R3", "codeVerifier must be 43 to 128 of A-Z a-z 0-9 - . _ ~");
        }
    }

    /// <summary>The issuer with its final slash (govbr.R1).</summary>
    private static string IssuerOf(string fn, string? given)
    {
        string issuer = given ?? ProductionIssuer;
        issuer = issuer.EndsWith('/') ? issuer : issuer + "/";
        Match local = LocalIssuer.Match(issuer);
        if (issuer is ProductionIssuer or StagingIssuer || (local.Success && int.Parse(local.Groups["port"].Value, CultureInfo.InvariantCulture) <= 65_535))
        {
            return issuer;
        }

        throw BrasilInterfaceApiException.BadArgument(fn, "issuer", "govbr.R1", "issuer must be a gov.br issuer or http://127.0.0.1:<port>/");
    }

    /// <summary>The JSON object of a 200 reply, else upstream (govbr.R5).</summary>
    private static JsonElement ObjectOf(string fn, Reply reply)
    {
        if (reply.Status != 200)
        {
            throw Rejected(fn, "govbr.R5", $"HTTP {reply.Status}");
        }

        return Http.JsonOf(reply.Text) is { ValueKind: JsonValueKind.Object } body ? body : throw Rejected(fn, "govbr.R5", "the reply is not a JSON object");
    }

    /// <summary>Who logged in, or null when the token fails a check of govbr.R6. The errors of the library can carry claims, so none leaves here (govbr.R8).</summary>
    private static async Task<GovbrSession?> SessionOfAsync(string token, JsonElement keySet, string issuer, GovbrExchangeRequest request)
    {
        var checks = new TokenValidationParameters
        {
            ValidAlgorithms = [SecurityAlgorithms.RsaSha256],
            ValidIssuer = issuer,
            ValidAudience = request.ClientId,
            IgnoreTrailingSlashWhenValidatingAudience = false,
            ClockSkew = TimeSpan.Zero,
            TryAllIssuerSigningKeys = false,
            IssuerSigningKeyResolver = (_, jwt, _, _) => KeyOf(((JsonWebToken)jwt).EncodedHeader, keySet) is { } key ? [key] : [],
        };
        TokenValidationResult result = await new JsonWebTokenHandler().ValidateTokenAsync(token, checks).ConfigureAwait(false);
        if (!result.IsValid)
        {
            return null;
        }

        // The library reads text as a number and the other way round, so the claims are read again from the checked token.
        JsonElement claims = JsonOf(((JsonWebToken)result.SecurityToken).EncodedPayload);
        string? sub = TextOf(claims, "sub");
        if (sub is null
            || Text.Trimmed(sub).Length == 0
            || TextOf(claims, "nonce") != request.ExpectedNonce
            || (claims.TryGetProperty("azp", out _) && TextOf(claims, "azp") != request.ClientId)
            || (claims.TryGetProperty("nbf", out JsonElement nbf) && nbf.ValueKind != JsonValueKind.Number)
            || claims.GetProperty("exp").ValueKind != JsonValueKind.Number)
        {
            return null;
        }

        return new GovbrSession(
            sub,
            issuer,
            (long)claims.GetProperty("exp").GetDouble(),
            TextOf(claims, "name"),
            TextOf(claims, "email"),
            EmailVerifiedOf(claims),
            AmrOf(claims),
            claims.TryGetProperty("reliability_info", out JsonElement reliability) ? TextOf(reliability, "level") : null);
    }

    /// <summary>The one RSA key of the jwk reply that the header names, or null. Keys and key addresses in the header are not read, and a critical extension (crit) is refused: the library ignores it (RFC 7515, section 4.1.11).</summary>
    private static RsaSecurityKey? KeyOf(string encodedHeader, JsonElement keySet)
    {
        JsonElement header = JsonOf(encodedHeader);
        string? kid = TextOf(header, "kid");
        if (kid is null || header.TryGetProperty("crit", out _))
        {
            return null;
        }

        JsonElement jwk = keySet.GetProperty("keys").EnumerateArray().Single(key =>
            TextOf(key, "kid") == kid
            && TextOf(key, "kty") == "RSA"
            && TextOf(key, "use") is null or "sig"
            && TextOf(key, "alg") is null or SecurityAlgorithms.RsaSha256);
        var parameters = new RSAParameters
        {
            Modulus = Base64UrlEncoder.DecodeBytes(TextOf(jwk, "n")),
            Exponent = Base64UrlEncoder.DecodeBytes(TextOf(jwk, "e")),
        };
        using var rsa = RSA.Create(parameters);
        return rsa.KeySize < MinKeyBits ? null : new RsaSecurityKey(parameters);
    }

    /// <summary>The JSON of one part of a token, or an undefined element: the library also takes text after the object.</summary>
    private static JsonElement JsonOf(string part) => Http.JsonOf(Base64UrlEncoder.Decode(part)).GetValueOrDefault();

    /// <summary>A text field of an object, or null when it is absent or not text.</summary>
    private static string? TextOf(JsonElement value, string name) =>
        value.ValueKind == JsonValueKind.Object && value.TryGetProperty(name, out JsonElement field) ? TextOf(field) : null;

    /// <summary>The text, or null for another type and for an escape that is not Unicode text, such as \ud800 with no pair.</summary>
    private static string? TextOf(JsonElement value)
    {
        try
        {
            return value.ValueKind == JsonValueKind.String ? value.GetString() : null;
        }
        catch (InvalidOperationException)
        {
            return null;
        }
    }

    /// <summary>The guide shows the text "true" where OpenID Connect has a boolean (govbr.R7).</summary>
    private static bool? EmailVerifiedOf(JsonElement claims) =>
        claims.TryGetProperty("email_verified", out JsonElement value)
            ? (value.ValueKind, TextOf(value)) switch
            {
                (JsonValueKind.True, _) or (_, "true") => true,
                (JsonValueKind.False, _) or (_, "false") => false,
                _ => null,
            }
            : null;

    private static List<string>? AmrOf(JsonElement claims)
    {
        if (!claims.TryGetProperty("amr", out JsonElement amr) || amr.ValueKind != JsonValueKind.Array)
        {
            return null;
        }

        List<string> ways = amr.EnumerateArray().Select(TextOf).OfType<string>().ToList();
        return ways.Count == amr.GetArrayLength() ? ways : null;
    }
}
