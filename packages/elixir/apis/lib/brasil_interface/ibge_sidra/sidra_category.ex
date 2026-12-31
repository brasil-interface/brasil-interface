# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.IbgeSidra.SidraCategory do
  @moduledoc "One classification dimension returned on a SIDRA data row (`ibgeSidra.R4`)."

  @enforce_keys [:classification, :code, :name]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          classification: String.t(),
          code: String.t(),
          name: String.t()
        }
end
