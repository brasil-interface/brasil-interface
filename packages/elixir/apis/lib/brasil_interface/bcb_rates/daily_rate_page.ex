# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.BcbRates.DailyRatePage do
  @moduledoc "One page of up to 100 daily interest rates (`bcbRates.R10`)."

  alias BrasilInterface.Apis.Shape
  alias BrasilInterface.BcbRates.DailyRate

  @page_size 100

  @type t :: %__MODULE__{items: [DailyRate.t()], has_more: boolean()}
  defstruct items: [], has_more: false

  @doc false
  @spec from_body(String.t(), term()) :: t()
  def from_body(fun, body) do
    rows =
      fun
      |> Shape.object(body)
      |> Map.get("value")
      |> Shape.list(fun, &DailyRate.read(fun, &1))

    has_more = length(rows) > @page_size

    %__MODULE__{
      items: if(has_more, do: Enum.take(rows, @page_size), else: rows),
      has_more: has_more
    }
  end
end
