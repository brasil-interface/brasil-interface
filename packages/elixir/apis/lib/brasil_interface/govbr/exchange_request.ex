# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Govbr.ExchangeRequest do
  @moduledoc """
  What `BrasilInterface.Govbr.exchange_code/2` needs (`govbr.R4`). `code` and `state` came back to
  `redirect_uri`; `expected_state`, `expected_nonce` and `code_verifier` were kept in the user's session.
  `issuer` has a default. `inspect/1` hides the secrets (`govbr.R8`).
  """

  @derive {Inspect, only: [:client_id, :redirect_uri, :issuer]}
  defstruct [
    :client_id,
    :client_secret,
    :redirect_uri,
    :code,
    :state,
    :expected_state,
    :expected_nonce,
    :code_verifier,
    :issuer
  ]

  @type t :: %__MODULE__{
          client_id: String.t(),
          client_secret: String.t(),
          redirect_uri: String.t(),
          code: String.t(),
          state: String.t(),
          expected_state: String.t(),
          expected_nonce: String.t(),
          code_verifier: String.t(),
          issuer: String.t() | nil
        }
end
