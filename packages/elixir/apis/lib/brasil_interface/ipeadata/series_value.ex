# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Ipeadata.SeriesValue do
  @moduledoc "One observation of an IPEADATA time series (ipeadata.R4)."

  alias BrasilInterface.Apis.IsoDate
  alias BrasilInterface.Apis.Shape

  @max_exp 324
  @decimal_token ~r/\A(-?)([0-9]+)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?\z/
  @date_prefix ~r/\A([0-9]{4}-[0-9]{2}-[0-9]{2})(?:\z|T)/

  defstruct [:code, :date, :value, :territory_level, :territory_code]

  @type t :: %__MODULE__{
          code: String.t(),
          date: String.t(),
          value: String.t() | nil,
          territory_level: String.t(),
          territory_code: String.t()
        }

  @spec read(String.t(), map()) :: t()
  def read(fun, raw) do
    %__MODULE__{
      code: Shape.text(fun, raw, "SERCODIGO"),
      date: iso_date_prefix(fun, raw, "VALDATA"),
      value: plain_decimal(fun, raw, "VALVALOR"),
      territory_level: Shape.text(fun, raw, "NIVNOME"),
      territory_code: Shape.text(fun, raw, "TERCODIGO")
    }
  end

  defp iso_date_prefix(fun, raw, key) do
    text = Shape.text(fun, raw, key)

    case Regex.run(@date_prefix, text) do
      [_, day] ->
        if IsoDate.parse_day(day) == nil, do: raise(Shape.mismatch(fun)), else: day

      _ ->
        raise Shape.mismatch(fun)
    end
  end

  defp plain_decimal(fun, raw, key) do
    case Map.fetch(raw, key) do
      {:ok, nil} -> nil
      {:ok, {:number, token}} when is_binary(token) -> expand(fun, token)
      _other -> raise Shape.mismatch(fun)
    end
  end

  defp expand(fun, token) do
    case Regex.run(@decimal_token, token) do
      [_, sign, int_part] ->
        format_parts(sign, int_part, "", 0)

      [_, sign, int_part, frac_part] ->
        format_parts(sign, int_part, frac_part, 0)

      [_, sign, int_part, frac_part, exp_str] ->
        exp = String.to_integer(exp_str)
        if abs(exp) > @max_exp, do: raise(Shape.mismatch(fun))
        format_parts(sign, int_part, frac_part, exp)

      _ ->
        raise Shape.mismatch(fun)
    end
  end

  defp format_parts(sign, int_part, frac_part, exp) do
    digits = int_part <> frac_part
    point = String.length(int_part) + exp

    expanded =
      cond do
        point <= 0 ->
          "0." <> String.duplicate("0", -point) <> digits

        point >= String.length(digits) ->
          digits <> String.duplicate("0", point - String.length(digits))

        true ->
          String.slice(digits, 0, point) <> "." <> String.slice(digits, point..-1//1)
      end

    trimmed =
      case String.split(expanded, ".", parts: 2) do
        [head, tail] ->
          h = String.trim_leading(head, "0")
          h = if h == "", do: "0", else: h
          t = String.trim_trailing(tail, "0")
          if t == "", do: h, else: h <> "." <> t

        [head] ->
          h = String.trim_leading(head, "0")
          if h == "", do: "0", else: h
      end

    if trimmed == "0", do: "0", else: sign <> trimmed
  end
end
