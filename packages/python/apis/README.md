# brasil-interface-apis

Clients for public Brazilian APIs. Today: Banco Central time series (`bcb_sgs`), IBGE localities and CNAE (`ibge`), BrasilAPI (`brasil_api`), CEP addresses from ViaCEP or BrasilAPI (`cep`), the gov.br login (`govbr`, for public bodies only) and the invoices a company received, from SEFAZ (`received_invoice`). Needs Python 3.12 or newer.

```python
from brasil_interface_apis import ibge
from brasil_interface_apis.bcb_sgs import get_series

states = ibge.list_states()
ipca = get_series(433, "2024-01-01", "2024-12-31")
```

The gov.br login has two functions. `govbr.authorization_url(AuthorizationRequest(...))` builds the address of the login page. `govbr.exchange_code(ExchangeRequest(...))` trades the code that came back for a checked `GovbrSession`. It retries nothing, because a code works once, and takes only `timeout` and `user_agent`; the server is the `issuer` of the request.

`received_invoice` reads the invoices (NF-e) and events that the tax authority keeps for a company. It needs the company's own certificate and key as PEM text, not a `.pfx`; the docstrings say how long to wait between calls.

```python
from pathlib import Path

from brasil_interface_apis import received_invoice

page = received_invoice.list_since(
    received_invoice.ListSinceRequest(
        certificate_pem=Path("cert.pem").read_text(),
        private_key_pem=Path("key.pem").read_text(),
        tax_id="12ABC34501DE35",
        after_nsu="0",  # the last_nsu of the page before
    ),
)
```

**`key.pem` is a secret and is not encrypted:** keep it readable only by the user that runs your program (`chmod 600 key.pem`) or in a secret store, and never commit it to a repository. The library writes it to no file, except on a platform where a pipe has no path, as Windows: there the key is for a moment in a private temporary file, encrypted with a password made for that one use. It retries nothing, and `base_url` is only for a fake server on 127.0.0.1, with `server_ca_pem`.

Every other function takes the keyword options `base_url`, `timeout` (seconds for each request, default 10) and `user_agent`. Failures are a `BrasilInterfaceApiError` with a `kind` (`ApiErrorKind`) and the spec `function` id. A GET is retried twice, after 1 and 2 seconds, on network errors, timeouts and HTTP 502, 503 and 504. A 429 is not retried; its error carries `retry_after` in seconds when the API gives one. Redirects are not followed.

The runtime dependencies are `PyJWT` and `cryptography`, which check the gov.br ID token and read the company's certificate and key. Its tests run against a local replay server and never reach a live service.
