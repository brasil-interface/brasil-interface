# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Apis.Wire do
  @moduledoc false
  # Builds a record struct from a JSON object for the apis eval registry (C-OPT-1, C-NAME-5).

  alias BrasilInterface.Apis.Error

  @spec record(String.t(), module(), term()) :: struct() | term()
  def record(function, module, map) when is_map(map) do
    known =
      module
      |> struct()
      |> Map.from_struct()
      |> Map.keys()
      |> Map.new(&{camel(&1), &1})

    Enum.reduce(map, struct(module), fn {key, value}, acc ->
      case Map.fetch(known, key) do
        {:ok, field} ->
          Map.put(acc, field, value)

        :error ->
          raise Error.bad_argument(function, key, "C-OPT-1", "#{function}: unknown field #{key}")
      end
    end)
  end

  def record(_function, _module, value), do: value

  @spec camel(atom()) :: String.t()
  def camel(key) do
    [head | rest] =
      key
      |> Atom.to_string()
      |> String.split("_")

    Enum.join([head | Enum.map(rest, &String.capitalize/1)])
  end
end
