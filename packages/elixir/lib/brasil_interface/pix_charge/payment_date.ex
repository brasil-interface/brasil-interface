# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.PixCharge.PaymentDate do
  @moduledoc false
  # The last day a charge with a due date can be paid (pixCharge.R16 to R19). The business days are those of `date`, as
  # in the legal deadlines: `uf` adds that state's holidays, and `closedDays` the ones the library does not know.

  alias BrasilInterface.Error
  alias BrasilInterface.Holidays
  alias BrasilInterface.IsoDate
  alias BrasilInterface.Options

  @spec get(term(), term(), term(), term()) :: {:ok, String.t()} | {:error, Error.t()}
  def get(due_date, validity_days, closed_days, opts) do
    function = "pixCharge.getLastPaymentDate"

    with {:ok, %{uf: uf}} <- Options.take(function, opts, uf: {:any, nil}),
         {:ok, rows} <- Holidays.rows(function, uf, "pixCharge.R17"),
         {:ok, days} <- check_days(function, validity_days),
         {:ok, closed} <- check_closed(function, closed_days),
         {:ok, due} <- check_due(function, due_date) do
      last = last_day(rows, closed, due, days)

      if IsoDate.in_range?(last),
        do: {:ok, IsoDate.iso(last)},
        else: {:error, out_of_range(function)}
    end
  end

  defp check_days(_function, days) when is_integer(days) and days >= 0, do: {:ok, days}

  defp check_days(function, _days) do
    message = "#{function}: validityDays must be 0 or more"
    {:error, Error.bad_argument(function, "validityDays", "pixCharge.R18", message)}
  end

  defp check_closed(function, closed_days) do
    days =
      if is_list(closed_days),
        do: for(day <- closed_days, do: IsoDate.parse_day(day)),
        else: [nil]

    if nil in days,
      do:
        {:error,
         Error.bad_argument(
           function,
           "closedDays",
           "pixCharge.R17",
           "#{function}: closedDays must be a list of dates"
         )},
      else: {:ok, days}
  end

  defp check_due(function, value) do
    case IsoDate.parse_day(value) do
      nil ->
        message = "#{function}: the due date is not a real day"
        {:error, Error.new(:invalid_input, function, message, "pixCharge.R18")}

      day ->
        {:ok, day}
    end
  end

  defp out_of_range(function) do
    Error.new(
      :out_of_range,
      function,
      "#{function}: the last day is after 9999-12-31",
      "pixCharge.R19"
    )
  end

  # The day a charge can be paid until: the due day, then `days` more days, each moved to the next open day (R16).
  defp last_day(rows, closed, due, days) do
    {first, years} = open_day(rows, closed, due, %{})
    {last, _years} = open_day(rows, closed, first + days, years)
    last
  end

  # The first day from `day` that is open: a business day that is not closed (R16, R17). Past 9999-12-31 it stops.
  defp open_day(rows, closed, day, years) do
    if IsoDate.in_range?(day) do
      {business?, years} = Holidays.business?(rows, day, years)

      if business? and day not in closed,
        do: {day, years},
        else: open_day(rows, closed, day + 1, years)
    else
      {day, years}
    end
  end
end
