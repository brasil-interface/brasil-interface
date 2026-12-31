# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Transferegov.ActionPlanPage do
  @moduledoc "One page of action plans with lookahead `has_more` (DEC-667)."

  alias BrasilInterface.Apis.Shape
  alias BrasilInterface.Transferegov.ActionPlan

  defstruct [:items, :has_more]

  @type t :: %__MODULE__{
          items: [ActionPlan.t()],
          has_more: boolean()
        }

  @spec decode(String.t(), term(), pos_integer()) :: t()
  def decode(fun, body, page_size) do
    rows = Shape.list(body, fun, &ActionPlan.read(fun, &1))
    has_more = length(rows) > page_size
    items = if has_more, do: Enum.take(rows, page_size), else: rows
    %__MODULE__{items: items, has_more: has_more}
  end
end
