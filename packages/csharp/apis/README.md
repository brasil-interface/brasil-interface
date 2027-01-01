# BrasilInterface.Apis

Clients for public Brazilian APIs. Today: Banco Central time series (`BcbSgs`), IBGE localities and CNAE (`Ibge`), BrasilAPI (`BrasilApi`), the CEP address search on ViaCEP (`Cep`) and the gov.br login for public bodies (`Govbr`).

```csharp
using BrasilInterface.Apis;

var states = await Ibge.ListStatesAsync();
var ipca = await BcbSgs.GetSeriesAsync(433, "2024-01-01", "2024-12-31");
```

The gov.br login takes a request record. Make a new random `State`, `Nonce` and `CodeVerifier` for each login and keep them in the user's session:

```csharp
Uri url = Govbr.AuthorizationUrl(new GovbrAuthorizationRequest
{
    ClientId = clientId,
    RedirectUri = redirectUri,
    State = state,
    Nonce = nonce,
    CodeVerifier = codeVerifier,
});

// When the user comes back to redirectUri with a code and a state:
GovbrSession session = await Govbr.ExchangeCodeAsync(new GovbrExchangeRequest
{
    ClientId = clientId,
    ClientSecret = clientSecret,
    RedirectUri = redirectUri,
    Code = code,
    State = returnedState,
    ExpectedState = state,
    ExpectedNonce = nonce,
    CodeVerifier = codeVerifier,
});
string cpf = session.Sub;
```

`ExchangeCodeAsync` takes the `Timeout` and `UserAgent` of a `ClientOptions`, but no `BaseUrl`: the `Issuer` of the request says where it goes. Nothing is retried, as a code works once.

Every other network function has an overload that takes a `ClientOptions`: `BaseUrl` (a `Uri`), `Timeout` (a `TimeSpan` for each request, default 10 seconds) and `UserAgent`. Each also takes a `CancellationToken` as its last argument. A cancelled call throws `OperationCanceledException`, not a `BrasilInterfaceApiException`. Failures are a `BrasilInterfaceApiException` with a `Kind` (`ApiErrorKind`) and the spec `Function` id. A GET is retried twice, after 1 and 2 seconds, on network errors, timeouts and HTTP 502, 503 and 504. A 429 is not retried; its error carries `RetryAfter` when the API gives one. Redirects are not followed.

`Municipality` is a class in `BrasilInterface` and a record in `BrasilInterface.Apis`. In a file that imports both, name one with an alias: `using IbgeMunicipality = BrasilInterface.Apis.Municipality;`.

`Microsoft.IdentityModel.JsonWebTokens` checks the gov.br token. It is the only runtime dependency. Its tests run against a local replay server and never reach a live service.
