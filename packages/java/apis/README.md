# brasil-interface-apis

Clients for public Brazilian APIs. Today: Banco Central time series (`BcbSgs`), IBGE localities and CNAE (`Ibge`), BrasilAPI (`BrasilApi`), the CEP address search on ViaCEP (`Cep`), the gov.br login, for public bodies only (`Govbr`), and the invoices a company received, from SEFAZ (`ReceivedInvoice`). Needs Java 21 or newer.

```java
import br.com.brasilinterface.apis.BcbSgs;
import br.com.brasilinterface.apis.Ibge;

var states = Ibge.listStates();
var ipca = BcbSgs.getSeries(433, "2024-01-01", "2024-12-31");
```

`ReceivedInvoice` reads the invoices (NF-e) and events that the tax authority keeps for a company. It needs the company's own certificate and key as PEM text, not a `.pfx`; the Javadoc says how long to wait between calls.

```java
var page =
    ReceivedInvoice.listSince(
        ListSinceRequest.builder()
            .certificatePem(Files.readString(Path.of("cert.pem")))
            .privateKeyPem(Files.readString(Path.of("key.pem")))
            .taxId("12ABC34501DE35")
            .afterNsu("0") // the lastNsu of the page before
            .build());
```

Only a PKCS 8 key works (`BEGIN PRIVATE KEY`), as the JDK reads no other. It is what `openssl pkcs12 -nodes` writes. To turn another one into it: `openssl pkcs8 -topk8 -nocrypt -in key.pem -out key8.pem`. **The key file is a secret and is not encrypted:** keep it readable only by the user that runs your program (`chmod 600 key.pem`) or in a secret store, and never commit it to a repository. A server that asks for the certificate only after the handshake works with TLS 1.2; with TLS 1.3 the JDK cannot answer it, and the call gives `network`. The library keeps the key in memory only. It retries nothing, and the `baseUrl` of `ReceivedInvoiceOptions` is only for a fake server on 127.0.0.1, with `serverCaPem`.

`ReceivedInvoice` does not use the context of `SSLContext.setDefault`, the algorithm of `ssl.TrustManagerFactory.algorithm` or `jdk.internal.httpclient.disableHostnameVerification`, so none of them turns off its check of the server; an authority in the trust store of the JVM (`javax.net.ssl.trustStore`) is still trusted.

Every other function has an overload that takes a `ClientOptions`: `baseUrl`, `timeout` (a `Duration` for each request, default 10 seconds) and `userAgent`. Failures are a `BrasilInterfaceApiException` with a `getKind()` (`ApiErrorKind`) and the spec `getFunction()` id. A GET is retried twice, after 1 and 2 seconds, on network errors, timeouts and HTTP 502, 503 and 504. A 429 is not retried; its error carries `getRetryAfter()` as a `Duration` when the API gives one. Redirects are not followed. The JDK HTTP client resends a GET once on its own when the server drops a connection before any reply, so the shared case `bcbSgs.getSeries.x011` is not applicable to this package (tag `library-resend`).

`Govbr` does not use the context of `SSLContext.setDefault`, so an authority that only that context trusts is not trusted in the login, and `jdk.internal.httpclient.disableHostnameVerification` does not turn off its check of the server name; an authority in the trust store of the JVM (`javax.net.ssl.trustStore`) still is.

The one runtime dependency is `com.nimbusds:nimbus-jose-jwt`, which checks the gov.br login token. Its tests run against a local replay server and never reach a live service.
