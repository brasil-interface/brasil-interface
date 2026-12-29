# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Holidays do
  @moduledoc false
  # The holiday rows by scope, and the business days that `date` and `legalDeadline` share (date.R5, R7, R17).

  alias BrasilInterface.Data
  alias BrasilInterface.Error
  alias BrasilInterface.IsoDate
  alias BrasilInterface.Uf

  @doc "The rows that hold a holiday in the national scope, and in `uf` when given. A UF with a row on hold is `unsupported`, named by `rule`."
  @spec rows(String.t(), String.t() | nil, String.t()) :: {:ok, [list()]} | {:error, Error.t()}
  def rows(function, uf, rule \\ "date.R7") do
    with {:ok, scope} <- scope(function, uf) do
      rows = Enum.filter(Data.date_holidays(), fn [row_uf | _rest] -> row_uf in ["BR", scope] end)

      if Enum.any?(rows, &(answer(&1) == "unsupported")),
        do: {:error, on_hold_error(function, scope, rule)},
        else: {:ok, Enum.filter(rows, &(answer(&1) == "holiday"))}
    end
  end

  @doc "Whether `day` is a business day of `rows`: Monday to Friday and not a holiday of them (date.R17). `years` caches each year's holidays (DEC-261) and comes back with the answer."
  @spec business?([list()], integer(), map()) :: {boolean(), map()}
  def business?(rows, day, years) do
    if IsoDate.weekday(day) in [0, 6] do
      {false, years}
    else
      {holidays, years} = holidays_of(rows, IsoDate.from_day(day).year, years)
      {IsoDate.iso(day) not in holidays, years}
    end
  end

  @doc "The ISO date that a row gives in `year`, when its law is in force on that date (date.R5), else nil."
  @spec date_of([term(), ...], integer()) :: String.t() | nil
  def date_of([_uf, rule, from, until, _answer, _name], year) do
    day = day_of_rule(rule, year)
    date = IsoDate.iso(day)
    if (from || date) <= date and date <= (until || date), do: date
  end

  defp scope(_function, nil), do: {:ok, "BR"}
  defp scope(function, uf), do: Uf.of(function, uf)

  defp on_hold_error(function, scope, rule) do
    Error.new(:unsupported, function, "#{function}: the holidays of #{scope} are on hold", rule)
  end

  defp answer([_uf, _rule, _from, _until, answer, _name]), do: answer

  defp holidays_of(rows, year, years) do
    case Map.fetch(years, year) do
      {:ok, holidays} ->
        {holidays, years}

      :error ->
        holidays =
          rows
          |> Enum.map(&date_of(&1, year))
          |> Enum.reject(&is_nil/1)

        {holidays, Map.put(years, year, holidays)}
    end
  end

  # The day a row's rule gives in a year: `MM-DD`, `easter+n`, `easter-n` or the SC rule (R13, R14).
  defp day_of_rule("easter" <> offset, year), do: easter(year) + String.to_integer(offset)

  defp day_of_rule("date.R13", year) do
    day = IsoDate.day_in(year, 11, 25)
    weekday = IsoDate.weekday(day)
    if weekday in [0, 6], do: day, else: day + 7 - weekday
  end

  defp day_of_rule(<<mm::binary-size(2), "-", dd::binary-size(2)>>, year),
    do: IsoDate.day_in(year, String.to_integer(mm), String.to_integer(dd))

  # Easter Sunday of a year, as a day (date.R11: Meeus, Jones and Butcher).
  defp easter(year) do
    a = rem(year, 19)
    b = div(year, 100)
    c = rem(year, 100)
    h = epact(a, b)
    l = rem(32 + 2 * rem(b, 4) + 2 * div(c, 4) - h - rem(c, 4), 7)
    day_of_easter(year, h + l - 7 * div(a + 11 * h + 22 * l, 451) + 114)
  end

  # Day `n` of the year counts from March 1 to the 31st, then April (Meeus: month n/31, day n mod 31 + 1).
  defp day_of_easter(year, n), do: IsoDate.day_in(year, div(n, 31), rem(n, 31) + 1)

  defp epact(a, b), do: rem(19 * a + b - div(b, 4) - golden_shift(b) + 15, 30)

  defp golden_shift(b), do: div(b - div(b + 8, 25) + 1, 3)
end
