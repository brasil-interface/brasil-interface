# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Aneel.TariffFlagPage do
  @moduledoc "One page of tariff flags (aneel.R3)."

  alias BrasilInterface.Aneel.TariffFlag
  alias BrasilInterface.Apis.Shape

  defstruct [:items, :has_more]

  @type t :: %__MODULE__{
          items: [TariffFlag.t()],
          has_more: boolean()
        }

  @doc false
  @spec read(String.t(), term(), integer()) :: t()
  def read(fun, body, offset) do
    result = envelope(fun, body)
    total = Shape.whole(fun, result, "total", 0)

    items =
      result
      |> Map.get("records")
      |> Shape.list(fun, &TariffFlag.read(fun, &1))

    %__MODULE__{items: items, has_more: offset + length(items) < total}
  end

  @doc false
  @spec envelope(String.t(), map()) :: map()
  def envelope(fun, body) do
    map = Shape.object(fun, body)

    case {Map.fetch(map, "success"), Map.fetch(map, "result")} do
      {{:ok, true}, {:ok, result}} when is_map(result) -> result
      _other -> raise Shape.mismatch(fun)
    end
  end
end
