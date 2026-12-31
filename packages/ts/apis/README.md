# @brasil-interface/apis

Clients for public Brazilian APIs. Today: Banco Central time series (`bcbSgs`) IBGE localities and CNAE (`ibge`), BrasilAPI (`brasilApi`) and the CEP address search on ViaCEP (`cep`).

```ts
import { bcbSgs, ibge } from "@brasil-interface/apis";

const states = await ibge.listStates();
const ipca = await bcbSgs.getSeries(433, "2024-01-01", "2024-12-31");
```

Every function takes the options `baseUrl`, `timeout` (milliseconds for each request, default 10 000) and `userAgent`. Failures are a `BrasilInterfaceApiError` with a `kind`. A GET is retried twice, after 1 and 2 seconds, on network errors, timeouts and HTTP 502, 503 and 504.

Only the gov.br login (`govbr.exchangeCode`) needs Node.js modules. They load at the first login, and where they do not exist the login fails with the kind `network` and sends nothing. The other clients load no Node.js module, but read a reply with the global `Buffer`: a runtime with none needs a polyfill.

`govbr` does not send its requests with `fetch`, so a proxy from `setGlobalDispatcher` or `NODE_USE_ENV_PROXY` is not used in the login, and `NODE_TLS_REJECT_UNAUTHORIZED=0` does not turn off its check of the server; an authority from `NODE_EXTRA_CA_CERTS` is still trusted.
