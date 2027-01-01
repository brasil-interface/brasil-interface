# brasil-interface/apis (PHP)

Clients for public Brazilian APIs: the Banco Central time series (`BcbSgs::getSeries`, `selic`), the PTAX
closing rate (`BcbPtax::getRate`), the Focus expectations (`BcbFocus::getExpectations`), IBGE localities and
CNAE (`Ibge::listStates`, `listRegions`, `listMunicipalities`, `getMunicipality`, `getCnae`), BrasilAPI
(`BrasilApi::cnpj`, `banks`, `ddd`, `holidays`, `fipe`, `isbn`, `ncm`, `pixParticipants`,
`registroBrAvailability`, `rates`, `cptec`), CEP lookups (`Cep::getAddressInfo`, which takes a `provider`
option, and `Cep::getInfoByAddress`) and the gov.br login for public bodies (`Govbr::authorizationUrl`,
`exchangeCode`).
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

Every other function takes the client options by name: `baseUrl` (a final `/` is dropped), `timeout` in seconds
(default 10, `0` or less is `invalid_argument`) and `userAgent` (default `brasil-interface/<version>`).

Errors are `BrasilInterface\Apis\BrasilInterfaceApiException` with a `kind` from `ApiErrorKind`. A
`rate_limited` error carries `retryAfter` in seconds when the API gave one.

`BcbFocus::getExpectations('IPCA')` reads every row of the indicator: about 49,000 in December 2026, 10 MB. That call
peaks at about 115 MiB of memory (measured on PHP 8.4), so leave room above PHP's default `memory_limit` of 128 MB if the
script holds other data. The returned list keeps about 26 MiB.

Clients never follow a redirect and, `exchangeCode` aside, retry only network errors, timeouts and 502 to 504, twice. Requests use
`ext-curl`. The spec is in `spec/domains/bcbSgs`, `bcbPtax`, `bcbFocus`, `ibge`, `brasilApi`, `cep` and `govbr`.
