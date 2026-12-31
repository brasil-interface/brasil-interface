# @brasil-interface/apis

Clients for public Brazilian APIs. Today: Banco Central time series (`bcbSgs`) IBGE localities and CNAE (`ibge`), BrasilAPI (`brasilApi`) and the CEP address search on ViaCEP (`cep`).

```ts
import { bcbSgs, ibge } from "@brasil-interface/apis";

const states = await ibge.listStates();
const ipca = await bcbSgs.getSeries(433, "2024-01-01", "2024-12-31");
```

Every function takes the options `baseUrl`, `timeout` (milliseconds for each request, default 10 000) and `userAgent`. Failures are a `BrasilInterfaceApiError` with a `kind`. A GET is retried twice, after 1 and 2 seconds, on network errors, timeouts and HTTP 502, 503 and 504.

On Node 22 and 24, `fetch` gives up on a connection that hangs after about 10 seconds, however long `timeout` is. With `timeout: 30_000`, a call to a server that never completes the connection failed with the kind `network` after 34 seconds and three tries. On Node 26 this still holds for the TCP connection, while a TLS handshake that hangs follows `timeout`. A server that connects and is slow to answer has the whole `timeout`, up to the 5 minutes that `fetch` itself waits for a reply on these versions.
