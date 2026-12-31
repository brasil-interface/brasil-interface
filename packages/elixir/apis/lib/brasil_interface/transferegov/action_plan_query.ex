# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Transferegov.ActionPlanQuery do
  @moduledoc "Filter and paging options for `BrasilInterface.Transferegov.list_action_plans/2` (DEC-666)."

  defstruct [:year, :beneficiary_cnpj, :page]

  @type t :: %__MODULE__{
          year: integer() | nil,
          beneficiary_cnpj: String.t() | nil,
          page: integer() | nil
        }
end
