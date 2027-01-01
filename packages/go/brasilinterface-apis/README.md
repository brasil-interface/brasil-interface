# brasilinterface-apis

Clients for public Brazilian APIs. Today: Banco Central time series (`bcbsgs`), IBGE localities and CNAE (`ibge`), BrasilAPI (`brasilapi`), addresses by CEP from ViaCEP or BrasilAPI (`cep`) the gov.br login, for public bodies only (`govbr`), and the invoices a company received, from SEFAZ (`receivedinvoice`). Needs Go 1.24 or newer.

```go
import (
	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/bcbsgs"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/brasilapi"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/cep"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/ibge"
)

states, err := ibge.ListStates(ctx)
ipca, err := bcbsgs.GetSeries(ctx, 433, "2024-01-01", "2024-12-31")
ddd, err := brasilapi.Ddd(ctx, "11")
addr, err := cep.GetAddressInfo(ctx, "01310-100", cep.WithProvider(cep.ProviderBrasilAPI))
```

The root package is `brasilinterfaceapis`; the examples import it as `apis`. Every function takes `context.Context` first, then its arguments, then the options `apis.WithBaseUrl`, `apis.WithTimeout` (for each request, default 10 seconds) and `apis.WithUserAgent`. Failures are an `*apis.Error` with a `Kind` and the spec `Function` id; read them with `errors.As`, or test the kind with `errors.Is(err, apis.ErrNotFound)`. A GET is retried twice, after 1 and 2 seconds, on network errors, timeouts and HTTP 502, 503 and 504. A 429 is not retried; its error carries `RetryAfter` when the API gives one. Redirects are not followed.

`receivedinvoice` reads the invoices (NF-e) and events that the tax authority keeps for a company. It needs the company's own certificate and key as PEM text, not a `.pfx`; the comments of each function say how long to wait between calls.

```go
page, err := receivedinvoice.ListSince(ctx, &receivedinvoice.ListSinceRequest{
	Company: receivedinvoice.Company{
		CertificatePem: receivedinvoice.NewSecret(certificate), // the text of cert.pem
		PrivateKeyPem:  receivedinvoice.NewSecret(key),         // the text of key.pem
		TaxId:          receivedinvoice.NewSecret("12ABC34501DE35"),
	},
	AfterNsu: &last, // the LastNsu of the page before; nil starts from 0
})
```

**`key.pem` is a secret and is not encrypted:** keep it readable only by the user that runs your program (`chmod 600 key.pem`) or in a secret store, and never commit it to a repository. The library keeps it in memory and writes it to no file. It retries nothing and uses no proxy, and `apis.WithBaseUrl` is only for a fake server on 127.0.0.1, with `receivedinvoice.WithServerCaPem`.

A server may ask for the certificate only after it reads the address. Go answers that in TLS 1.2, once per connection. In TLS 1.3 it cannot, and the call fails with `network`.

The one dependency outside the standard library is `github.com/go-jose/go-jose/v4`, which checks the gov.br login token. `brasilinterfaceapis.SpecVersion` is the spec version this module implements. Its tests run against a local replay server and `httptest` servers, and never reach a live service.
