# brasil_interface_apis

Network clients for the Brazilian public APIs, for Elixir. Core rules live in the `brasil_interface` package, which this package does not depend on.

- `BrasilInterface.BcbSgs`: time series of the Banco Central do Brasil SGS (`get_series/4`, `get_series!/4`, `selic/3`, `selic!/3`).
- `BrasilInterface.BcbPtax`: the PTAX closing rate of a currency on a day (`get_rate/3`, `get_rate!/3`).
- `BrasilInterface.BcbFocus`: the annual Focus expectations of one indicator (`get_expectations/2`, `get_expectations!/2`).
- `BrasilInterface.Ibge`: states, regions, municipalities and CNAE subclasses from IBGE.
- `BrasilInterface.BrasilApi`: CNPJ, banks, DDD, holidays, FIPE brands, ISBN, NCM, Pix participants, `.br` availability, rates and CPTEC forecasts from BrasilAPI.
- `BrasilInterface.Cep`: addresses by CEP (`get_address_info/2`, with `provider: :viaCep` or `:brasilApi`) and the ViaCEP search by UF, city and street.
- `BrasilInterface.Govbr`: the gov.br login, for public bodies only: the login address (`authorization_url/1`) and who logged in (`exchange_code/2`). It takes `timeout` and `user_agent`, and the issuer in place of `base_url`. On Erlang/OTP 26 and older, [jose](https://hex.pm/packages/jose) needs a JSON library such as `jason` in your deps.
- `BrasilInterface.ReceivedInvoice`: the invoices (NF-e) and events that the tax authority keeps for a company (`list_since/2`, `get_by_nsu/2`, `get_by_key/2`). It needs the company's own certificate and key, as PEM text. `openssl pkcs12` makes both from a `.pfx`; the key is a secret and is not encrypted. On Erlang/OTP 26 and older, the status of the TLS process of OTP (`:sys.get_status`, observer) shows the key while a call runs; use OTP 27 or newer. When `has_more` is false, wait one hour before the next call. It takes `timeout` and `user_agent`; `base_url`, with `server_ca_pem`, is only for a fake server, `https://127.0.0.1:<port>/`.

In `ReceivedInvoice`, `timeout` covers the reading of the documents too: a call that reads many large invoices may need more than the default. A hostile reply of 16 MiB can take about 2 GB of memory while it is read. To limit that, set `:erlang.system_flag(:max_heap_size, %{size: words, kill: true, error_logger: false})` when the program starts (a word has 8 bytes): it holds for every process started after it, and a call that goes over it gives `network`. The flag of the calling process alone does nothing, because each try has its own process.

Each function takes its options as a keyword list: `base_url`, `timeout` (milliseconds, default 10 000), `user_agent`. Unknown options are `invalid_argument`.

Functions return `{:ok, value}` or `{:error, %BrasilInterface.Apis.Error{}}`. The `!` twins raise the error; `Govbr` and `ReceivedInvoice` have none. Errors carry a `kind`: `network`, `timeout`, `not_found`, `rate_limited` (with `retry_after` in seconds), `auth`, `upstream`, `invalid_argument` or `invalid_input`.

Requests use [Mint](https://hex.pm/packages/mint) over HTTP/1.1, one connection per request, with TLS peer verification against the OS trust store. Each try runs in a short-lived process that the call ends at its deadline; no pool starts. They never follow redirects, and retry at most twice (1 s, then 2 s) on network errors, timeouts, 502, 503 and 504. `Govbr` and `ReceivedInvoice` never retry.

```sh
nix develop .#elixir -c make -C packages/elixir/apis ci
```
