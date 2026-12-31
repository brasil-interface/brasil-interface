namespace BrasilInterface.Apis;

/// <summary>What Govbr.AuthorizationUrl needs (govbr.R2). Make a new random State, Nonce and CodeVerifier for each login, and keep them in the user's session. ToString hides them.</summary>
public sealed record GovbrAuthorizationRequest
{
    /// <summary>The client id gov.br gave.</summary>
    public required string ClientId { get; init; }

    /// <summary>The address gov.br sends the user back to, as registered. It is sent as it was written.</summary>
    public required Uri RedirectUri { get; init; }

    /// <summary>New and random for each login.</summary>
    public required string State { get; init; }

    /// <summary>New and random for each login.</summary>
    public required string Nonce { get; init; }

    /// <summary>New and random for each login, 43 to 128 characters (govbr.R3).</summary>
    public required string CodeVerifier { get; init; }

    /// <summary>Null means Govbr.DefaultScope. Must include openid.</summary>
    public string? Scope { get; init; }

    /// <summary>Govbr.ProductionIssuer (also when null), Govbr.StagingIssuer, or http://127.0.0.1:port/ for the fake server (govbr.R1).</summary>
    public string? Issuer { get; init; }

    /// <summary>The request without its state, nonce and code verifier (govbr.R8).</summary>
    public override string ToString() =>
        $"{nameof(GovbrAuthorizationRequest)} {{ ClientId = {ClientId}, RedirectUri = {RedirectUri}, Scope = {Scope}, Issuer = {Issuer} }}";
}

/// <summary>What Govbr.ExchangeCodeAsync needs (govbr.R4). ToString hides the secret, the code, the states, the nonce and the code verifier.</summary>
public sealed record GovbrExchangeRequest
{
    /// <summary>The client id gov.br gave.</summary>
    public required string ClientId { get; init; }

    /// <summary>The client secret gov.br gave.</summary>
    public required string ClientSecret { get; init; }

    /// <summary>The same address as in the authorization request.</summary>
    public required Uri RedirectUri { get; init; }

    /// <summary>The code that came back to RedirectUri. It works once.</summary>
    public required string Code { get; init; }

    /// <summary>The state that came back to RedirectUri.</summary>
    public required string State { get; init; }

    /// <summary>The state kept in the user's session.</summary>
    public required string ExpectedState { get; init; }

    /// <summary>The nonce kept in the user's session.</summary>
    public required string ExpectedNonce { get; init; }

    /// <summary>The code verifier kept in the user's session.</summary>
    public required string CodeVerifier { get; init; }

    /// <summary>As in GovbrAuthorizationRequest.</summary>
    public string? Issuer { get; init; }

    /// <summary>The request without anything secret (govbr.R8).</summary>
    public override string ToString() =>
        $"{nameof(GovbrExchangeRequest)} {{ ClientId = {ClientId}, RedirectUri = {RedirectUri}, Issuer = {Issuer} }}";
}

/// <summary>Who logged in (govbr.R7). An optional value that gov.br did not send is null.</summary>
/// <param name="Sub">The CPF, as gov.br sent it.</param>
/// <param name="Issuer">The issuer, with its final slash.</param>
/// <param name="ExpiresAt">Seconds since 1970 when the ID token ends.</param>
/// <param name="Name">The name.</param>
/// <param name="Email">The email address.</param>
/// <param name="EmailVerified">Whether gov.br checked the email address.</param>
/// <param name="Amr">How the user logged in, e.g. passwd.</param>
/// <param name="Level">The account level, e.g. gold.</param>
public sealed record GovbrSession(
    string Sub,
    string Issuer,
    long ExpiresAt,
    string? Name,
    string? Email,
    bool? EmailVerified,
    IReadOnlyList<string>? Amr,
    string? Level);
