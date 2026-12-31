# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.IbgeSidra.SidraQuery do
  @moduledoc "Query parameters for an IBGE SIDRA aggregate table (`ibgeSidra.R1`, `R2`)."

  defstruct [
    :table,
    :territory_level,
    :territory,
    :variable,
    :period,
    :classifications
  ]

  @type t :: %__MODULE__{
          table: term(),
          territory_level: term(),
          territory: term(),
          variable: term(),
          period: term(),
          classifications: term()
        }
end
