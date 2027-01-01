# @brasil-interface/apis

Clients for public Brazilian APIs. Today: Banco Central time series (`bcbSgs`) IBGE localities and CNAE (`ibge`), BrasilAPI (`brasilApi`) and the CEP address search on ViaCEP (`cep`).

```ts
import { bcbSgs, ibge } from "@brasil-interface/apis";

const states = await ibge.listStates();
const ipca = await bcbSgs.getSeries(433, "2024-01-01", "2024-12-31");
```

Every function takes the options `baseUrl`, `timeout` (milliseconds for each request, default 10 000) and `userAgent`. Failures are a `BrasilInterfaceApiError` with a `kind`. A GET is retried twice, after 1 and 2 seconds, on network errors, timeouts and HTTP 502, 503 and 504.

The entry `@brasil-interface/apis/received-invoice` is for Node.js only. It reads the invoices (NF-e) and events that the tax authority keeps for a company, with the company's own certificate and key in PEM. When `hasMore` is false, wait one hour before the next call: an earlier one blocks the CNPJ for one hour, and each call during the block starts the hour again. Call `listSince` at least once every 60 days for each CPF or base CNPJ (the first 8 characters): after that the service stops giving it numbers (NSU), and what comes until the next call never gets one. The service allows 20 calls an hour of `getByNsu` and `getByKey`: count them together. The XML signature of a document is not checked.

It does not take a `.pfx`. To turn one into PEM:

```sh
umask 077                                                            # only your user can read the files
openssl pkcs12 -in a1.pfx -clcerts -nokeys -out cert.pem              # the company's certificate
openssl pkcs12 -in a1.pfx -cacerts -nokeys >> cert.pem                # the intermediate ones, after it
openssl pkcs12 -in a1.pfx -nocerts -nodes -out key.pem                # the key
chmod 600 key.pem                                                    # also when the file was already there
```

For an old file (OpenSSL 3 says that RC2 or the algorithm is unsupported), add `-legacy` after `pkcs12`. **`key.pem` is a secret and is not encrypted:** keep it readable only by the user that runs your program (`chmod 600 key.pem`) or in a secret store, and never commit it to a repository.

Besides that entry, only the gov.br login (`govbr.exchangeCode`) needs Node.js modules. They load at the first login, and where they do not exist the login fails with the kind `network` and sends nothing. The other clients load no Node.js module.

`govbr` does not send its requests with `fetch`, so a proxy from `setGlobalDispatcher` or `NODE_USE_ENV_PROXY` is not used in the login, and `NODE_TLS_REJECT_UNAUTHORIZED=0` does not turn off its check of the server; an authority from `NODE_EXTRA_CA_CERTS` is still trusted.

On Node 22 and 24, `fetch` gives up on a connection that hangs after about 10 seconds, however long `timeout` is. With `timeout: 30_000`, a call to a server that never completes the connection failed with the kind `network` after 34 seconds and three tries. On Node 26 this still holds for the TCP connection, while a TLS handshake that hangs follows `timeout`. A server that connects and is slow to answer has the whole `timeout`, up to the 5 minutes that `fetch` itself waits for a reply on these versions.
