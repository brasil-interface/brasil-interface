# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Rent do
  @moduledoc """
  The rent adjusted by the accumulated change of an index, month by month (rent.R1 to R8).

  `adjust/2` takes the rent of today and the monthly changes of the index in percent, from 12 to 600 months,
  and gives the adjusted rent and the factor, both as text. The arithmetic is exact: money is never a float.
  """

  alias BrasilInterface.Error
  alias BrasilInterface.Normalise

  defmodule Adjustment do
    @moduledoc "What `adjust/2` returns: the adjusted rent with two places and the factor with eight (rent.R5, R6)."
    defstruct [:amount, :factor]

    @type t :: %__MODULE__{amount: String.t(), factor: String.t()}
  end

  @amount ~r/\A(?<whole>[0-9]+)(?:\.(?<cents>[0-9]{1,2}))?\z/
  @rate ~r/\A(?<sign>-?)(?<whole>[0-9]{1,3})(?:\.(?<places>[0-9]{1,10}))?\z/
  # 100%, in units of 10^-10 of a percent, so every change in percent with up to 10 places is a whole number.
  @one 10 ** 12
  @scale 10 ** 8
  # R8, in centavos.
  @limit 10 ** 14

  @doc """
  The rent of today adjusted by the monthly changes of an index, by the method of the Banco Central (rent.R4 to R7).
  `amount` is the rent of today, like `"1500.00"`. `monthly_rates` lists the change of each month in percent, like
  `"0.52"`, from 12 to 600 months; `bcbSgs.ipca` gives them for the IPCA. A fall of the index lowers the rent (R7).
  Errors: `invalid_argument` for bad `monthlyRates`, `invalid_input` for a bad amount, `out_of_range` for a rent of
  one trillion or more.
  """
  @spec adjust(term(), term()) :: {:ok, Adjustment.t()} | {:error, Error.t()}
  def adjust(amount, monthly_rates) do
    function = "rent.adjust"

    with {:ok, rates} <- rates_of(function, monthly_rates),
         {:ok, today} <- cents_of(function, amount) do
      factor = factor_of(rates)
      adjusted = rounded(today * factor, @scale)

      if today >= @limit or adjusted >= @limit do
        message = "#{function}: the rent is one trillion or more"
        {:error, Error.new(:out_of_range, function, message, "rent.R8")}
      else
        {:ok, %Adjustment{amount: decimal(adjusted, 2), factor: decimal(factor, 8)}}
      end
    end
  end

  @doc "Like `adjust/2`, raising on error."
  @spec adjust!(term(), term()) :: Adjustment.t()
  def adjust!(amount, monthly_rates) do
    amount
    |> adjust(monthly_rates)
    |> Error.unwrap!()
  end

  # The monthly changes as integers (R2), in a list of 12 to 600 items (R3). Checked in that order.
  defp rates_of(function, monthly_rates) do
    rates = if is_list(monthly_rates), do: Enum.map(monthly_rates, &rate_of/1), else: [nil]

    cond do
      nil in rates ->
        message = "#{function}: monthlyRates must be a list like 0.52"
        {:error, Error.bad_argument(function, "monthlyRates", "rent.R2", message)}

      length(rates) not in 12..600 ->
        message = "#{function}: monthlyRates must have 12 to 600 months"
        {:error, Error.bad_argument(function, "monthlyRates", "rent.R3", message)}

      true ->
        {:ok, rates}
    end
  end

  # A change in percent in units of 10^-10 percent, or nil when it is not text of that shape or is -100 or less.
  defp rate_of(value) when is_binary(value) do
    case Regex.named_captures(@rate, value) do
      %{"sign" => sign, "whole" => whole, "places" => places} ->
        units = String.to_integer(sign <> whole <> String.pad_trailing(places, 10, "0"))
        if units > -@one, do: units, else: nil

      nil ->
        nil
    end
  end

  defp rate_of(_value), do: nil

  # The product of (1 + change) over the months, exact, then rounded to eight places (R4, R5).
  defp factor_of(rates) do
    product = Enum.reduce(rates, 1, fn rate, all -> all * (@one + rate) end)
    rounded(product * @scale, Integer.pow(@one, length(rates)))
  end

  # The rent in centavos (R1). The text is trimmed as currency.format trims it.
  defp cents_of(function, amount) do
    case Regex.named_captures(@amount, Normalise.bounded(amount) || "") do
      %{"whole" => whole, "cents" => cents} ->
        {:ok, String.to_integer(whole <> String.pad_trailing(cents, 2, "0"))}

      nil ->
        message = "#{function}: amount is not like 1234.5"
        {:error, Error.new(:invalid_input, function, message, "rent.R1")}
    end
  end

  # n / d, rounded half up. Both are positive here.
  defp rounded(n, d), do: div(2 * n + d, 2 * d)

  # A whole number of units with `places` places: 109299949 with 8 places is "1.09299949".
  defp decimal(units, places) do
    {whole, fraction} =
      units
      |> Integer.to_string()
      |> String.pad_leading(places + 1, "0")
      |> String.split_at(-places)

    "#{whole}.#{fraction}"
  end
end
