# @brasil-interface/apis

Clients for public Brazilian APIs. Today: Banco Central time series (`bcbSgs`) IBGE localities and CNAE (`ibge`), BrasilAPI (`brasilApi`) and the CEP address search on ViaCEP (`cep`).

```ts
import { bcbSgs, ibge } from "@brasil-interface/apis";

const states = await ibge.listStates();
const ipca = await bcbSgs.getSeries(433, "2024-01-01", "2024-12-31");
```

Every function takes the options `baseUrl`, `timeout` (milliseconds for each request, default 10 000) and `userAgent`. Failures are a `BrasilInterfaceApiError` with a `kind`. A GET is retried twice, after 1 and 2 seconds, on network errors, timeouts and HTTP 502, 503 and 504.

The entry `@brasil-interface/apis/received-invoice` is for Node.js only. It reads the invoices (NF-e) and events that the tax authority keeps for a company, with the company's own certificate and key in PEM. When `hasMore` is false, wait one hour before the next call: an earlier one blocks the CNPJ for one hour, and each call during the block starts the hour again. Call `listSince` at least once every 60 days: after that the service stops giving numbers (NSU) to the CNPJ, and what came in between never gets one. The XML signature of a document is not checked.
