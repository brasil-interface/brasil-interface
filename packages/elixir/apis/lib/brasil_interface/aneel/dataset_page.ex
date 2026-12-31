# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Aneel.DatasetPage do
  @moduledoc "One page of dataset summaries (aneel.R6)."

  alias BrasilInterface.Aneel.DatasetSummary
  alias BrasilInterface.Aneel.TariffFlagPage
  alias BrasilInterface.Apis.Shape

  defstruct [:items, :has_more]

  @type t :: %__MODULE__{
          items: [DatasetSummary.t()],
          has_more: boolean()
        }

  @doc false
  @spec read(String.t(), term(), integer()) :: t()
  def read(fun, body, start) do
    result = TariffFlagPage.envelope(fun, body)
    count = TariffFlagPage.read_int(fun, result, "count")

    items =
      result
      |> Map.get("results")
      |> Shape.list(fun, &DatasetSummary.read(fun, &1))

    %__MODULE__{items: items, has_more: start + length(items) < count}
  end
end
