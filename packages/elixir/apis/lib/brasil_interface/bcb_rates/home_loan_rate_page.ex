# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.BcbRates.HomeLoanRatePage do
  @moduledoc "One page of up to 100 monthly home-loan interest rates (`bcbRates.R5`)."

  alias BrasilInterface.Apis.Shape
  alias BrasilInterface.BcbRates.HomeLoanRate

  @page_size 100

  @type t :: %__MODULE__{items: [HomeLoanRate.t()], has_more: boolean()}
  defstruct items: [], has_more: false

  @doc false
  @spec from_body(String.t(), term()) :: t()
  def from_body(fun, body) do
    rows =
      fun
      |> Shape.object(body)
      |> Map.get("value")
      |> Shape.list(fun, &HomeLoanRate.read(fun, &1))

    has_more = length(rows) > @page_size

    %__MODULE__{
      items: if(has_more, do: Enum.take(rows, @page_size), else: rows),
      has_more: has_more
    }
  end
end
