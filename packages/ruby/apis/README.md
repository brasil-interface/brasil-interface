# brasil_interface-apis

Network clients for Brazilian public APIs, in Ruby. The gem stands alone: it does not load the core
`brasil_interface` gem. Its runtime dependencies are `jwt`, which checks the gov.br ID token, and `rexml`, the XML
parser that comes with Ruby, which reads the received invoices.

- `BrasilInterface::BcbSgs.get_series(code, start_date, end_date, **options)`: points of a Central Bank
  time series (SGS), split into windows of at most ten years.
- `BrasilInterface::Ibge`: `list_states`, `list_regions`, `list_municipalities(uf)`,
  `get_municipality(code)`, `get_cnae(code)`.
- `BrasilInterface::BrasilApi`: `cnpj(cnpj)`, `banks`, `ddd(ddd)`, `holidays(year)`, `fipe`, `isbn(isbn)`,
  `ncm(code)`, `pix_participants`, `registro_br_availability(domain)`, `rates`, `cptec(city_id)`.
- `BrasilInterface::Cep`: `get_address_info(cep, provider: :viaCep)` (or `:brasilApi`) and
  `get_info_by_address(uf, city, street)`, which searches ViaCEP.
- `BrasilInterface::Govbr`: `authorization_url(client_id:, redirect_uri:, state:, nonce:, code_verifier:)` and
  `exchange_code(client_id:, client_secret:, redirect_uri:, code:, state:, expected_state:, expected_nonce:,
  code_verifier:)`, the gov.br login, for public bodies only. Both take `issuer:`; `exchange_code` also takes
  `timeout:` and `user_agent:`, and retries nothing, because a code works once.
- `BrasilInterface::ReceivedInvoice`: `list_since(after_nsu:)`, `get_by_nsu(nsu:)` and `get_by_key(key:)`, the invoices
  and events the tax authority keeps for a company. Each also takes `certificate_pem:`, `private_key_pem:` (the
  company's own certificate and key, in PEM), `tax_id:`, `environment:` (`:production` or `:test`) and `state_code:`.
  Keep `last_nsu`, and when `has_more` is false wait one hour, or the service blocks the CNPJ. Nothing is retried.
  A change to `OpenSSL::SSL::VERIFY_PEER` or to the checks in `OpenSSL::SSL::SSLContext::DEFAULT_PARAMS` does not turn off
  the check of the server; an authority that the program adds to `DEFAULT_CERT_STORE` or `DEFAULT_PARAMS` is still trusted,
  and the other settings of that store, such as its date, count too. A `debug_output` in
  `Net::HTTP.default_configuration` prints the request with the CNPJ, but not the key.
  The connection is TLS 1.2 or later, unless the program sets `min_version`, `ssl_version` and a lower cipher level in
  `DEFAULT_PARAMS` together: then TLS 1.1 is possible, with the server still checked.
- Every error is `BrasilInterface::ApiError`, with `kind`, `function` and, for `rate_limited`,
  `retry_after` in seconds. Kinds follow the spec (`invalid_argument`, `invalid_input`, `not_found`,
  `rate_limited`, `auth`, `timeout`, `network`, `upstream`).

Options: `base_url:`, `timeout:` (seconds, the whole request), `user_agent:`. Requests use `net/http`,
never follow redirects, and retry network errors, timeouts, 502, 503 and 504 twice (after 1 s and 2 s).

A change to `OpenSSL::SSL::VERIFY_PEER` or to `OpenSSL::SSL::SSLContext::DEFAULT_PARAMS` does not turn off the check of
the server in `Govbr`; an authority from `SSL_CERT_FILE` or `DEFAULT_CERT_STORE` is still trusted, and the proxy of
`http_proxy` is still used (`net/http` does not read `https_proxy`).

Tests: `bundle exec rake test` from `packages/ruby` runs the unit tests and the shared conformance cases.
Nothing calls a live service; the tests replay recorded cases.
