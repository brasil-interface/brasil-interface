# brasil-interface-apis

Clients for public Brazilian APIs. Today: Banco Central time series (`bcb_sgs`), IBGE localities and CNAE (`ibge`), BrasilAPI (`brasil_api`), CEP addresses from ViaCEP or BrasilAPI (`cep`) and the gov.br login (`govbr`, for public bodies only). Needs Python 3.12 or newer.

```python
from brasil_interface_apis import ibge
from brasil_interface_apis.bcb_sgs import get_series

states = ibge.list_states()
ipca = get_series(433, "2024-01-01", "2024-12-31")
```

The gov.br login has two functions. `govbr.authorization_url(AuthorizationRequest(...))` builds the address of the login page. `govbr.exchange_code(ExchangeRequest(...))` trades the code that came back for a checked `GovbrSession`. It retries nothing, because a code works once, and takes only `timeout` and `user_agent`; the server is the `issuer` of the request.

Every other function takes the keyword options `base_url`, `timeout` (seconds for each request, default 10) and `user_agent`. Failures are a `BrasilInterfaceApiError` with a `kind` (`ApiErrorKind`) and the spec `function` id. A GET is retried twice, after 1 and 2 seconds, on network errors, timeouts and HTTP 502, 503 and 504. A 429 is not retried; its error carries `retry_after` in seconds when the API gives one. Redirects are not followed.

The runtime dependencies are `PyJWT` and `cryptography`, which check the gov.br ID token. Its tests run against a local replay server and never reach a live service.
