# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoice.GetByKeyRequest do
  @moduledoc """
  What `BrasilInterface.ReceivedInvoice.get_by_key/2` needs (`receivedInvoice.R1` to `R3`).

  - `certificate_pem`: the certificate of the company or person in PEM, then any others of its chain.
  - `private_key_pem`: its key in PEM, not encrypted. Keep it as you keep a password.
  - `tax_id`: the CNPJ, letters included, or the CPF to read for, with or without its mask.
  - `key`: an NF-e key of model 55.
  - `environment`: `:production` (the default) or `:test`.
  - `state_code`: the IBGE code of a state, e.g. `"35"`, or `nil`.

  `inspect/1` hides the first three (`receivedInvoice.R10`).
  """

  @derive {Inspect, except: [:certificate_pem, :private_key_pem, :tax_id]}
  defstruct [:certificate_pem, :private_key_pem, :tax_id, :key, :environment, :state_code]

  @type t :: %__MODULE__{
          certificate_pem: String.t(),
          private_key_pem: String.t(),
          tax_id: String.t(),
          key: String.t(),
          environment: :production | :test | nil,
          state_code: String.t() | nil
        }
end
