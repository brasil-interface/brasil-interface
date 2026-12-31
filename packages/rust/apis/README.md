# brasil_interface_apis

Blocking clients for Brazilian public APIs and services: Banco Central time series (`bcb_sgs`), PTAX rates (`bcb_ptax`) and Focus expectations (`bcb_focus`), IBGE localities and CNAE (`ibge`), BrasilAPI (`brasil_api`), addresses by CEP from ViaCEP or BrasilAPI (`cep`), the gov.br login, for public bodies only (`govbr`), and the invoices (NF-e) and events that the tax authority keeps for a company (`received_invoice`).

```rust
use std::time::Duration;
use brasil_interface_apis::{ClientOptions, bcb_sgs, ibge};

let states = ibge::list_states()?;
let options = ClientOptions { timeout: Some(Duration::from_secs(3)), ..ClientOptions::default() };
let ipca = bcb_sgs::get_series_with(433, "2024-01-01", "2024-03-31", options)?;
```

Failures are `ApiError` with an `ApiErrorKind`. A GET is tried again after 1 and 2 seconds on network errors, timeouts and HTTP 502, 503 and 504. On HTTP 429, `retry_after` says how long the API asked to wait.

`govbr::authorization_url` builds the address of the login page and `govbr::exchange_code` returns who logged in, after `jsonwebtoken` checks the token. Neither is tried again. `brasili govbr-server` is a fake server to test with.

`received_invoice::list_since`, `get_by_nsu` and `get_by_key` take the company's ICP-Brasil certificate and its key as PEM text. The key stays in memory: it is in no file, log or error. The library trusts the Mozilla roots that come with it, not those of the system. A server that asks for the certificate only after the handshake gives `Network`. Keep `last_nsu` and send it as the next `after_nsu`. When `has_more` is false, wait one hour: an earlier call blocks the CNPJ.

**Turn off the `trace` level of `ureq_proto` in your logger.** At `trace`, that dependency logs the headers it sends and the whole reply, after TLS. For `received_invoice` that is the invoices; for `govbr`, the client secret and the tokens. The key of the certificate is never there. With `env_logger`: `RUST_LOG=trace,ureq_proto=info`.

The crate has no Cargo features: `serde` only reads the replies. The core crate, `brasil_interface`, has no dependencies at all. `SPEC_VERSION` is the spec version this crate implements.
