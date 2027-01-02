# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.LegalDeadline do
  @moduledoc """
  The due day of a deadline in days (legalDeadline.R1 to R14). Dates are ISO strings (C-SIG-10).

  The start day is never counted. `closedDays` lists the days without court hours that the library does not know (R3).
  `uf` adds that state's holidays (R9). Each function returns `{:ok, iso_date}` or `{:error, error}`.
  """

  alias BrasilInterface.Error
  alias BrasilInterface.Holidays
  alias BrasilInterface.IsoDate
  alias BrasilInterface.Options

  @last_day IsoDate.day_in(9999, 12, 31)

  @doc """
  The due day of a deadline in business days, under the CPC and the CLT (R4, R5, R7, R8). The start day `date` is not counted,
  and 20 December to 20 January suspends the count. `closedDays` lists the days without court hours that federal and state law
  do not set: municipal holidays, optional days off, suspensions. Pass `[]` for none.
  Errors: `invalid_input` for a bad date, `invalid_argument` for bad `days`, `closedDays` or options, `unsupported` for a UF
  whose holidays are on hold, `out_of_range` past 9999-12-31.
  """
  @spec get_civil_due_date(term(), term(), term(), keyword() | nil) ::
          {:ok, String.t()} | {:error, Error.t()}
  def get_civil_due_date(date, days, closed_days, opts \\ []) do
    function = "legalDeadline.getCivilDueDate"

    with {:ok, %{uf: uf, federal_court: federal?}} <-
           Options.take(function, opts, uf: {:any, nil}, federal_court: {:boolean, false}),
         {:ok, rows} <- court_calendar(function, uf, federal?),
         {:ok, start, closed} <- read(function, date, days, closed_days),
         {:ok, due, _years} <- nth(function, start, days, open_day(rows, closed, true), %{}) do
      {:ok, IsoDate.iso(due)}
    end
  end

  @doc "Like `get_civil_due_date/4`, raising on error."
  @spec get_civil_due_date!(term(), term(), term(), keyword() | nil) :: String.t()
  def get_civil_due_date!(date, days, closed_days, opts \\ []) do
    date
    |> get_civil_due_date(days, closed_days, opts)
    |> Error.unwrap!()
  end

  @doc """
  The due day of a deadline in calendar days, under the CPP (R8, R10, R11). It starts on the first court day after `date`, and a
  due day without court hours moves to the next one that has them. 20 December to 20 January suspends the count.
  `federalCourt` and the errors are those of `get_civil_due_date/4`.
  """
  @spec get_criminal_due_date(term(), term(), term(), keyword() | nil) ::
          {:ok, String.t()} | {:error, Error.t()}
  def get_criminal_due_date(date, days, closed_days, opts \\ []) do
    criminal_due_date("legalDeadline.getCriminalDueDate", date, days, closed_days, opts, true)
  end

  @doc "Like `get_criminal_due_date/4`, raising on error."
  @spec get_criminal_due_date!(term(), term(), term(), keyword() | nil) :: String.t()
  def get_criminal_due_date!(date, days, closed_days, opts \\ []) do
    date
    |> get_criminal_due_date(days, closed_days, opts)
    |> Error.unwrap!()
  end

  @doc """
  The due day of a deadline in calendar days, under CPP art. 798-A (R8, R10, R11): the count has no 20 December to 20 January
  recess, for a defendant in custody, Lei Maria da Penha and urgent measures. Otherwise as `get_criminal_due_date/4`.
  """
  @spec get_urgent_criminal_due_date(term(), term(), term(), keyword() | nil) ::
          {:ok, String.t()} | {:error, Error.t()}
  def get_urgent_criminal_due_date(date, days, closed_days, opts \\ []) do
    criminal_due_date(
      "legalDeadline.getUrgentCriminalDueDate",
      date,
      days,
      closed_days,
      opts,
      false
    )
  end

  @doc "Like `get_urgent_criminal_due_date/4`, raising on error."
  @spec get_urgent_criminal_due_date!(term(), term(), term(), keyword() | nil) :: String.t()
  def get_urgent_criminal_due_date!(date, days, closed_days, opts \\ []) do
    date
    |> get_urgent_criminal_due_date(days, closed_days, opts)
    |> Error.unwrap!()
  end

  # The criminal count for both functions. `recess?` is whether 20 December to 20 January suspends it (R8).
  defp criminal_due_date(function, date, days, closed_days, opts, recess?) do
    with {:ok, %{uf: uf, federal_court: federal?}} <-
           Options.take(function, opts, uf: {:any, nil}, federal_court: {:boolean, false}),
         {:ok, rows} <- court_calendar(function, uf, federal?),
         {:ok, start, closed} <- read(function, date, days, closed_days),
         {:ok, due, _years} <-
           criminal_walk(function, start, days, open_day(rows, closed, recess?), recess?) do
      {:ok, IsoDate.iso(due)}
    end
  end

  # Day 1 is the first court day after `start`. Then the count runs to day `days`, and the due day follows (R10, R11).
  defp criminal_walk(function, start, days, open, recess?) do
    counts = fn day, years -> {counts?(day, recess?), years} end

    with {:ok, first, years} <- nth(function, start, 1, open, %{}),
         {:ok, last, years} <- nth(function, first, days - 1, counts, years) do
      nth(function, last - 1, 1, open, years)
    end
  end

  @doc """
  The due day of a deadline in calendar days, under Lei 9.784/1999, the federal administrative procedure (R12). Nothing
  suspends it, and a due day that is not a business day moves to the next one. `closedDays` and the errors are those of
  `get_civil_due_date/4`.
  """
  @spec get_administrative_due_date(term(), term(), term(), keyword() | nil) ::
          {:ok, String.t()} | {:error, Error.t()}
  def get_administrative_due_date(date, days, closed_days, opts \\ []) do
    function = "legalDeadline.getAdministrativeDueDate"

    with {:ok, %{uf: uf}} <- Options.take(function, opts, uf: {:any, nil}),
         {:ok, rows} <- Holidays.rows(function, uf, "legalDeadline.R9"),
         {:ok, start, closed} <- read(function, date, days, closed_days),
         {:ok, last, years} <-
           nth(function, start, days, fn _day, years -> {true, years} end, %{}),
         {:ok, due, _years} <- nth(function, last - 1, 1, open_day(rows, closed, false), years) do
      {:ok, IsoDate.iso(due)}
    end
  end

  @doc "Like `get_administrative_due_date/4`, raising on error."
  @spec get_administrative_due_date!(term(), term(), term(), keyword() | nil) :: String.t()
  def get_administrative_due_date!(date, days, closed_days, opts \\ []) do
    date
    |> get_administrative_due_date(days, closed_days, opts)
    |> Error.unwrap!()
  end

  # The count, the closed days and the start day, checked in that order (R2, R3, R1).
  defp read(function, date, days, closed_days) do
    with :ok <- check_days(function, days),
         {:ok, closed} <- check_closed(function, closed_days),
         {:ok, start} <- check_date(function, date) do
      {:ok, start, closed}
    end
  end

  defp check_days(_function, days) when is_integer(days) and days >= 1, do: :ok

  defp check_days(function, _days) do
    message = "#{function}: days must be a whole number, 1 or more"
    {:error, Error.bad_argument(function, "days", "legalDeadline.R2", message)}
  end

  defp check_closed(function, closed_days) do
    case parse_closed(closed_days, []) do
      {:ok, days} ->
        {:ok, MapSet.new(days)}

      :error ->
        message = "#{function}: closedDays must be a list of dates"
        {:error, Error.bad_argument(function, "closedDays", "legalDeadline.R3", message)}
    end
  end

  defp parse_closed([], acc), do: {:ok, acc}

  defp parse_closed([day | rest], acc) do
    case IsoDate.parse_day(day) do
      nil -> :error
      parsed -> parse_closed(rest, [parsed | acc])
    end
  end

  defp parse_closed(_other, _acc), do: :error

  defp check_date(function, date) do
    case IsoDate.parse_day(date) do
      nil ->
        message = "#{function}: the date is not a real day"
        {:error, Error.new(:invalid_input, function, message, "legalDeadline.R1")}

      day ->
        {:ok, day}
    end
  end

  # The holiday rows of `uf` (R9), with the days that close the courts (R5), and those of R6 under federal_court.
  defp court_calendar(function, uf, federal?) do
    with {:ok, rows} <- Holidays.rows(function, uf, "legalDeadline.R9") do
      rules =
        if federal?, do: ["easter-47", "12-08" | federal_rules()], else: ["easter-47", "12-08"]

      {:ok, Enum.map(rules, &["BR", &1, nil, nil, "holiday", "court"]) ++ rows}
    end
  end

  defp federal_rules do
    ["easter-48", "08-11", "11-01", "11-02"] ++
      Enum.map(-4..0, &"easter#{&1}") ++
      Enum.map(1..6, &"01-0#{&1}") ++
      Enum.map(20..31, &"12-#{&1}")
  end

  # A day that counts and is open: a business day of `rows`, not in `closed`, outside the recess if `recess?` (R5, R8).
  defp open_day(rows, closed, recess?) do
    fn day, years ->
      {open?, years} = Holidays.business?(rows, day, years)
      {open? and counts?(day, recess?) and not MapSet.member?(closed, day), years}
    end
  end

  # Whether a day counts for the deadline: every day, or outside the recess of R8 when `recess?`.
  defp counts?(day, recess?), do: not recess? or outside_recess?(day)

  # Whether a day is outside 20 December to 20 January (R8).
  defp outside_recess?(day) do
    iso = IsoDate.iso(day)
    month_day = String.slice(iso, 5..-1//1)
    month_day > "01-20" and month_day < "12-20"
  end

  # The n-th day after `from` that counts, or `from` when n is 0. `years` is the cache of `Holidays.business?/3`.
  # A day that counts is at least one day away, so too many days for the room left fail at once (R14).
  defp nth(_function, from, 0, _counts, years), do: {:ok, from, years}

  defp nth(function, from, n, counts, years) do
    day = from + 1

    if n > @last_day - day + 1 do
      message = "#{function}: the due day is after 9999-12-31"
      {:error, Error.new(:out_of_range, function, message, "legalDeadline.R14")}
    else
      {counted?, years} = counts.(day, years)
      nth(function, day, if(counted?, do: n - 1, else: n), counts, years)
    end
  end
end
