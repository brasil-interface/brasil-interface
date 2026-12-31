# BrasilInterface.Apis

Clients for public Brazilian APIs. Today: Banco Central time series (`BcbSgs`), IBGE localities and CNAE (`Ibge`), BrasilAPI (`BrasilApi`), the CEP address search on ViaCEP (`Cep`), the gov.br login for public bodies (`Govbr`), and the invoices a company received, from SEFAZ (`ReceivedInvoice`, on Linux only).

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

`ReceivedInvoice` reads the invoices (NF-e) and events that the tax authority keeps for a company. It needs the company's own certificate and key as PEM text, not a `.pfx`; the comments of each function say how long to wait between calls.

```csharp
ReceivedInvoicePage page = await ReceivedInvoice.ListSinceAsync(new ListSinceRequest
{
    CertificatePem = await File.ReadAllTextAsync("cert.pem"),
    PrivateKeyPem = await File.ReadAllTextAsync("key.pem"),
    TaxId = "12ABC34501DE35",
    AfterNsu = "0", // the LastNsu of the page before
});
```

**The key file is a secret and is not encrypted:** keep it readable only by the user that runs your program (`chmod 600 key.pem`) or in a secret store, and never commit it to a repository. The library keeps it in memory only, so these functions work on Linux and stop with a `Network` error on Windows and macOS. On Windows .NET shows a client certificate only when its key is in a key store (`EphemeralKeySet` does not work there), and it adds the intermediate certificates to a certificate store. On macOS it writes the key to a temporary keychain file. On Linux .NET itself reads the certificate stores of the user (`~/.dotnet/corefx/cryptography/x509stores`) to complete the chains, as in any HTTPS call, and changes nothing there. The call is not retried and uses no proxy, and the `BaseUrl` of `ReceivedInvoiceOptions` is only for a fake server on 127.0.0.1, with `ServerCaPem`.

Every other network function has an overload that takes a `ClientOptions`: `BaseUrl` (a `Uri`), `Timeout` (a `TimeSpan` for each request, default 10 seconds) and `UserAgent`. Each also takes a `CancellationToken` as its last argument. A cancelled call throws `OperationCanceledException`, not a `BrasilInterfaceApiException`. Failures are a `BrasilInterfaceApiException` with a `Kind` (`ApiErrorKind`) and the spec `Function` id. A GET is retried twice, after 1 and 2 seconds, on network errors, timeouts and HTTP 502, 503 and 504. A 429 is not retried; its error carries `RetryAfter` when the API gives one. Redirects are not followed.

`Municipality` is a class in `BrasilInterface` and a record in `BrasilInterface.Apis`. In a file that imports both, name one with an alias: `using IbgeMunicipality = BrasilInterface.Apis.Municipality;`.

`Microsoft.IdentityModel.JsonWebTokens` checks the gov.br token. It is the only runtime dependency. Its tests run against a local replay server and never reach a live service.
