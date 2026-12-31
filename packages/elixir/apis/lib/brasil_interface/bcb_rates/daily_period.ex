# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.BcbRates.DailyPeriod do
  @moduledoc "One available daily period from `ConsultaDatas` (`bcbRates.R11`)."

  alias BrasilInterface.Apis.Shape

  @enforce_keys [:start_date, :end_date]
  defstruct @enforce_keys

  @type t :: %__MODULE__{start_date: String.t(), end_date: String.t()}

  @doc false
  @spec list_from_body(String.t(), term()) :: [t()]
  def list_from_body(fun, body) do
    fun
    |> Shape.object(body)
    |> Map.get("value")
    |> Shape.list(fun, fn raw ->
      row = Shape.object(fun, raw)

      %__MODULE__{
        start_date: Shape.text(fun, row, "inicioPeriodo"),
        end_date: Shape.text(fun, row, "fimPeriodo")
      }
    end)
  end
end
