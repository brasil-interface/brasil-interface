# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.NfeCheck.Item do
  @moduledoc false

  alias BrasilInterface.Cfop
  alias BrasilInterface.Csosn
  alias BrasilInterface.Cst
  alias BrasilInterface.Ncm
  alias BrasilInterface.NfeCheck.ItemInput
  alias BrasilInterface.Normalise

  @item_scale 1_000_000_000_000
  @decimal_pattern ~r/\A([0-9]+)(?:\.([0-9]+))?\z/

  @spec check(ItemInput.t()) :: [String.t()]
  def check(%ItemInput{} = fields) do
    []
    |> add_if(not Ncm.valid?(fields.ncm_code), "invalid_ncm")
    |> add_if(not Cfop.valid?(fields.cfop_code), "invalid_cfop")
    |> add_if(
      not Cst.valid?(fields.tax_situation) and not Csosn.valid?(fields.tax_situation),
      "invalid_tax_situation"
    )
    |> check_item_amounts(fields.quantity, fields.unit_price, fields.item_total_cents)
    |> Enum.reverse()
  end

  defp add_if(issues, true, code), do: [code | issues]
  defp add_if(issues, false, _code), do: issues

  defp non_negative_int?(value), do: is_integer(value) and value >= 0

  defp parse_decimal_scaled(value, max_int, max_frac) when is_binary(value) do
    if String.valid?(value) do
      case Regex.run(@decimal_pattern, Normalise.trim(value)) do
        [_match, int_part] -> scale_parts(int_part, "", max_int, max_frac)
        [_match, int_part, frac_part] -> scale_parts(int_part, frac_part, max_int, max_frac)
        _other -> nil
      end
    else
      nil
    end
  end

  defp parse_decimal_scaled(_value, _max_int, _max_frac), do: nil

  defp scale_parts(int_part, frac_part, max_int, max_frac) do
    if byte_size(int_part) > max_int or byte_size(frac_part) > max_frac do
      nil
    else
      String.to_integer(int_part <> String.pad_trailing(frac_part, max_frac, "0"))
    end
  end

  defp round_half_even_div(numerator, denom) do
    q = div(numerator, denom)
    r = rem(numerator, denom)
    twice = r * 2

    if twice > denom or (twice == denom and rem(q, 2) != 0) do
      q + 1
    else
      q
    end
  end

  defp check_item_amounts(issues, quantity, unit_price, item_total) do
    q_scaled = parse_decimal_scaled(quantity, 11, 4)
    u_scaled = parse_decimal_scaled(unit_price, 11, 10)

    if is_nil(q_scaled) or is_nil(u_scaled) or not non_negative_int?(item_total) do
      ["invalid_amount" | issues]
    else
      expected_cents = round_half_even_div(q_scaled * u_scaled, @item_scale)
      add_if(issues, abs(expected_cents - item_total) > 1, "item_total_mismatch")
    end
  end
end
