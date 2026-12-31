# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.IbgeSidra.SidraValue do
  @moduledoc "One data row returned by IBGE SIDRA (`ibgeSidra.R4`, `R5`)."

  @enforce_keys [
    :level_code,
    :level_name,
    :territory_code,
    :territory_name,
    :variable_code,
    :variable_name,
    :period_code,
    :period_name,
    :unit_code,
    :unit_name,
    :classifications,
    :value,
    :status,
    :range_code
  ]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          level_code: String.t(),
          level_name: String.t(),
          territory_code: String.t(),
          territory_name: String.t(),
          variable_code: String.t(),
          variable_name: String.t(),
          period_code: String.t(),
          period_name: String.t(),
          unit_code: String.t() | nil,
          unit_name: String.t() | nil,
          classifications: [BrasilInterface.IbgeSidra.SidraCategory.t()],
          value: String.t() | nil,
          status: String.t() | nil,
          range_code: String.t() | nil
        }
end
