# brasil-interface/apis (PHP)

Clients for public Brazilian APIs: the Banco Central time series (`BcbSgs::getSeries`, `selic`), the PTAX
closing rate (`BcbPtax::getRate`), the Focus expectations (`BcbFocus::getExpectations`), IBGE localities and
CNAE (`Ibge::listStates`, `listRegions`, `listMunicipalities`, `getMunicipality`, `getCnae`), BrasilAPI
(`BrasilApi::cnpj`, `banks`, `ddd`, `holidays`, `fipe`, `isbn`, `ncm`, `pixParticipants`,
`registroBrAvailability`, `rates`, `cptec`), CEP lookups (`Cep::getAddressInfo`, which takes a `provider`
option, and `Cep::getInfoByAddress`), the gov.br login for public bodies (`Govbr::authorizationUrl`,
`exchangeCode`) and the invoices a company received (`ReceivedInvoice::listSince`, `getByNsu`, `getByKey`).
The package does not depend on `brasil-interface/core`.

```php
use BrasilInterface\Apis\BcbSgs;
use BrasilInterface\Apis\Ibge;

$points = BcbSgs::getSeries(433, '2024-01-01', '2024-03-31', timeout: 5);
$municipality = Ibge::getMunicipality('3550308');
```

The gov.br login takes a request object. Make a new random `state`, `nonce` and `codeVerifier` for each login and keep
them in the user's session:

```php
use BrasilInterface\Apis\Govbr;
use BrasilInterface\Apis\GovbrAuthorizationRequest;
use BrasilInterface\Apis\GovbrExchangeRequest;

$url = Govbr::authorizationUrl(new GovbrAuthorizationRequest($clientId, $redirectUri, $state, $nonce, $codeVerifier));

// When the user comes back to $redirectUri with a code and a state:
$session = Govbr::exchangeCode(new GovbrExchangeRequest(
    clientId: $clientId,
    clientSecret: $clientSecret,
    redirectUri: $redirectUri,
    code: $code,
    state: $returnedState,
    expectedState: $state,
    expectedNonce: $nonce,
    codeVerifier: $codeVerifier,
));
$session->sub; // the CPF
```

`firebase/php-jwt` checks the token. `exchangeCode` takes `timeout` and `userAgent`; the `issuer` of the request says
where it goes, and nothing is retried, as a code works once.

The received invoices need the company's own ICP-Brasil certificate and its key, as PEM text (never a path or a `.pfx`):

```php
use BrasilInterface\Apis\ReceivedInvoice;
use BrasilInterface\Apis\ReceivedInvoiceListSinceRequest;

$page = ReceivedInvoice::listSince(new ReceivedInvoiceListSinceRequest($certificatePem, $privateKeyPem, $cnpj, $lastNsu));
foreach ($page->documents as $document) {
    $document->xml; // store it
}
$page->lastNsu; // keep it: it is the next $lastNsu
```

When `hasMore` is false, wait one hour: an earlier call blocks the CNPJ. The key goes to curl from memory, never through a
file, so `ext-curl` needs libcurl 7.77 or later with OpenSSL, and a call fails when PHP started with `SSLKEYLOGFILE` set. Nothing is
retried. The rules, and how to turn a `.pfx` into PEM, are in `spec/domains/receivedInvoice`.

Two things the library cannot stop:

- **`SSLKEYLOGFILE` in PHP-FPM.** When this variable is set for the FPM service, `curl` writes the secrets of each connection
  to that file, and whoever has them can read a recorded connection. With `clear_env` on (the default) the library does not
  see the variable. Take it out of the service (its systemd unit or container), start FPM again, and delete the file.
- **`var_export`, `http_build_query`, `foreach` and a cast to array** of a request show the private key. `var_dump`, `print_r`
  and `json_encode` hide it, and `serialize` fails.

Every other function takes the client options by name: `baseUrl` (a final `/` is dropped), `timeout` in seconds
(default 10, `0` or less is `invalid_argument`) and `userAgent` (default `brasil-interface/<version>`).

Errors are `BrasilInterface\Apis\BrasilInterfaceApiException` with a `kind` from `ApiErrorKind`. A
`rate_limited` error carries `retryAfter` in seconds when the API gave one.

`BcbFocus::getExpectations('IPCA')` reads every row of the indicator: about 49,000 in December 2026, 10 MB. That call
peaks at about 115 MiB of memory (measured on PHP 8.4), so leave room above PHP's default `memory_limit` of 128 MB if the
script holds other data. The returned list keeps about 26 MiB.

Clients never follow a redirect and, `exchangeCode` and `ReceivedInvoice` aside, retry only network errors, timeouts and 502 to 504, twice. Requests use
`ext-curl`. The spec is in `spec/domains/bcbSgs`, `bcbPtax`, `bcbFocus`, `ibge`, `brasilApi`, `cep`, `govbr` and `receivedInvoice`.
