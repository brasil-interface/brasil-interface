# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Aneel.TariffFlagPage do
  @moduledoc "One page of tariff flags (aneel.R3)."

  alias BrasilInterface.Aneel.TariffFlag
  alias BrasilInterface.Apis.Shape

  @whole_max 9_007_199_254_740_991

  defstruct [:items, :has_more]

  @type t :: %__MODULE__{
          items: [TariffFlag.t()],
          has_more: boolean()
        }

  @doc false
  @spec read(String.t(), term(), integer()) :: t()
  def read(fun, body, offset) do
    result = envelope(fun, body)
    total = read_int(fun, result, "total")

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

  # A whole number from 0 to 2^53 - 1, from its decimal text, so `144.0` is 144.
  @doc false
  @spec read_int(String.t(), map(), String.t()) :: integer()
  def read_int(fun, map, key) do
    text = Shape.decimal(fun, map, key)

    if Regex.match?(~r/\A[0-9]+\z/, text) and String.to_integer(text) <= @whole_max,
      do: String.to_integer(text),
      else: raise(Shape.mismatch(fun))
  end
end
