# brasil_interface_apis (Dart)

Network clients for Brazilian public APIs. It is a separate package: it does not import `brasil_interface`.

- `bcb_sgs.dart`: `getSeries`, a value series of the Central Bank (SGS) between two ISO dates, in windows of at most ten years.
- `ibge.dart`: `listStates`, `listRegions`, `listMunicipalities`, `getMunicipality`, `getCnae`.
- `brasil_api.dart`: `cnpj`, `banks`, `ddd`, `holidays`, `fipe`, `isbn`, `ncm`, `pixParticipants`, `registroBrAvailability`, `rates`, `cptec` (BrasilAPI, no key).
- `cep.dart`: `getAddressInfo` (ViaCEP by default, or `provider: Provider.brasilApi`) and `getInfoByAddress` (ViaCEP search by UF, city and street).
- `govbr.dart`: `authorizationUrl` and `exchangeCode`, the gov.br login, for public bodies only.
- `received_invoice.dart`: `listSince`, `getByNsu` and `getByKey`, the invoices (NF-e) and events that the tax authority keeps for a company. It needs the company's own certificate and key, as PEM text. `openssl pkcs12` makes both from a `.pfx`; the key is a secret and is not encrypted. When `hasMore` is false, wait one hour before the next call.

```dart
import 'package:brasil_interface_apis/bcb_sgs.dart' as bcb_sgs;

final points = await bcb_sgs.getSeries(433, '2024-01-01', '2024-03-31');
```

## Options

Every function takes the named options `baseUrl`, `timeout` (a `Duration`, default 10 s, covers the whole request, body included, for each try) and `userAgent` (default `brasil-interface/1.1.0`). A zero or negative timeout raises `invalid_argument`. One final `/` on `baseUrl` is dropped. `govbr` takes `issuer`, from a closed list, in place of `baseUrl`. `received_invoice` takes `baseUrl` only for a fake server, `https://127.0.0.1:<port>/`, together with `serverCaPem`.

`govbr` and `received_invoice` do not use the client of the program's `HttpOverrides` (`createHttpClient`), so one that takes every certificate does not expose the secret they send. `govbr` still uses the proxy of its `findProxyFromEnvironment`; `received_invoice` never uses a proxy. The other clients use both.

In `received_invoice`, `timeout` covers the request and its reply, not the reading of the documents: that blocks the isolate, for some seconds with many large invoices. In an app with a screen, call it in another isolate (`Isolate.run`).

`govbr` does not use the HTTP client of the `HttpOverrides` of the program, so one that takes every certificate does not expose the client secret and the login; a proxy that the overrides set in `findProxyFromEnvironment` is still used. The other clients use all of the overrides.

## Errors

Every error is a `BrasilInterfaceApiException` with a `kind` (`ErrorKind`): `invalidArgument` and `invalidInput` are checked before any request; `network`, `timeout`, `notFound`, `rateLimited` (with `retryAfter`, a `Duration`), `auth`, `upstream` are network errors. Clients never follow a redirect, and retry only on connection failures, timeouts, 502, 503 and 504, after 1 s and 2 s. `govbr` and `received_invoice` never retry.

## Tests

`dart test` runs the unit tests and every network case of `spec/cases` and `tools/replay/cases` against the replay server. No test calls a live service.
