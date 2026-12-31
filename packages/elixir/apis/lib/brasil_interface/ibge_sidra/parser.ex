# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.IbgeSidra.Parser do
  @moduledoc false

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.IbgeSidra.SidraCategory
  alias BrasilInterface.IbgeSidra.SidraValue

  @fun "ibgeSidra.query"
  @header_nc "Nível Territorial (Código)"
  @header_v "Valor"
  @decimal ~r/\A-?[0-9]+(?:\.[0-9]+)?\z/
  @range_code ~r/\A[A-WY-Z]\z/
  @dim_name ~r/\AD([0-9]+)N\z/
  @special_marks %{
    "-" => "zero",
    ".." => "not_applicable",
    "..." => "not_available",
    "X" => "suppressed"
  }

  @spec parse_body(term()) :: [SidraValue.t()]
  def parse_body([%{"NC" => @header_nc, "V" => @header_v} = header | rows]) do
    slots = classification_slots(header)
    Enum.map(rows, &parse_row(&1, slots))
  end

  def parse_body(_other),
    do: raise(Error.new(:upstream, @fun, "#{@fun}: invalid SIDRA header", "C-ERR-2"))

  defp classification_slots(header) do
    header
    |> Enum.reduce([], fn {key, value}, acc ->
      case Regex.run(@dim_name, key) do
        [_match, num] -> add_slot(String.to_integer(num), value, acc)
        nil -> acc
      end
    end)
    |> Enum.sort_by(fn {idx, _label} -> idx end)
  end

  defp add_slot(idx, _value, acc) when idx < 4, do: acc

  defp add_slot(idx, value, acc) when is_binary(value), do: [{idx, value} | acc]

  defp add_slot(_idx, _value, _acc),
    do: raise(Error.new(:upstream, @fun, "#{@fun}: invalid classification header", "C-ERR-2"))

  defp parse_row(row, slots) when is_map(row) do
    {value, status, range_code} = parse_value(req_str(row, "V"))

    %SidraValue{
      level_code: req_str(row, "NC"),
      level_name: req_str(row, "NN"),
      territory_code: req_str(row, "D1C"),
      territory_name: req_str(row, "D1N"),
      variable_code: req_str(row, "D2C"),
      variable_name: req_str(row, "D2N"),
      period_code: req_str(row, "D3C"),
      period_name: req_str(row, "D3N"),
      unit_code: opt_str(row, "MC"),
      unit_name: opt_str(row, "MN"),
      classifications: build_categories(row, slots),
      value: value,
      status: status,
      range_code: range_code
    }
  end

  defp parse_row(_other, _slots),
    do: raise(Error.new(:upstream, @fun, "#{@fun}: invalid SIDRA row", "C-ERR-2"))

  defp build_categories(row, slots) do
    Enum.map(slots, fn {idx, label} ->
      %SidraCategory{
        classification: label,
        code: req_str(row, "D#{idx}C"),
        name: req_str(row, "D#{idx}N")
      }
    end)
  end

  defp parse_value(raw) do
    case Map.fetch(@special_marks, raw) do
      {:ok, mark} -> {nil, mark, nil}
      :error -> parse_numeric_or_range(raw)
    end
  end

  defp parse_numeric_or_range(raw) do
    cond do
      Regex.match?(@range_code, raw) -> {nil, "range", raw}
      Regex.match?(@decimal, raw) -> {raw, nil, nil}
      true -> raise Error.new(:upstream, @fun, "#{@fun}: invalid SIDRA value", "C-ERR-2")
    end
  end

  defp req_str(row, key) do
    case Map.get(row, key) do
      value when is_binary(value) -> value
      _other -> raise Error.new(:upstream, @fun, "#{@fun}: missing or invalid #{key}", "C-ERR-2")
    end
  end

  defp opt_str(row, key) do
    case Map.get(row, key) do
      nil -> nil
      "" -> nil
      value when is_binary(value) -> value
      _other -> raise Error.new(:upstream, @fun, "#{@fun}: invalid #{key}", "C-ERR-2")
    end
  end
end
