# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Govbr.AuthorizationRequest do
  @moduledoc """
  What `BrasilInterface.Govbr.authorization_url/1` needs (`govbr.R2`). `state`, `nonce` and
  `code_verifier` (43 to 128 characters, `govbr.R3`) are new and random for each login: keep them in the
  user's session. `scope` and `issuer` have defaults. `inspect/1` hides the secrets (`govbr.R8`).
  """

  @derive {Inspect, only: [:client_id, :redirect_uri, :scope, :issuer]}
  defstruct [:client_id, :redirect_uri, :state, :nonce, :code_verifier, :scope, :issuer]

  @type t :: %__MODULE__{
          client_id: String.t(),
          redirect_uri: String.t(),
          state: String.t(),
          nonce: String.t(),
          code_verifier: String.t(),
          scope: String.t() | nil,
          issuer: String.t() | nil
        }
end
