# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Freight do
  @moduledoc """
  The minimum freight floor of a full-load truck trip, by the ANTT table in force on the day (freight.R1 to R7).

  Distances and money are text, like `"123.4"`, and the arithmetic is exact: nothing is ever a float.
  """

  alias BrasilInterface.Data.FreightFreight
  alias BrasilInterface.Error
  alias BrasilInterface.IsoDate

  defmodule Input do
    @moduledoc """
    A trip for `BrasilInterface.Freight.calculate/1`: the day (`YYYY-MM-DD`), the ANTT table (`A` to `D`), the cargo
    type (like `granel_solido`), every axle of the vehicle combination, the loaded distance and, when its payment is
    due, the distance of the empty return (freight.R1, R2, R4, R5).
    """
    @enforce_keys [:date, :table, :cargo, :axles, :distance_km]
    defstruct [:date, :table, :cargo, :axles, :distance_km, :empty_return_km]

    @type t :: %__MODULE__{
            date: String.t() | nil,
            table: String.t() | nil,
            cargo: String.t() | nil,
            axles: integer() | nil,
            distance_km: String.t() | nil,
            empty_return_km: String.t() | nil
          }
  end

  defmodule Result do
    @moduledoc """
    What `BrasilInterface.Freight.calculate/1` returns: the floor in reais, the distance (`ccd`, R$/km) and loading
    (`cc`, R$) coefficients, the axle column used, which can differ from the count asked (freight.R4), and the
    official act of the table with its first and last day.
    """
    @enforce_keys [:floor, :ccd, :cc, :axles, :act, :valid_from, :valid_until]
    defstruct [:floor, :ccd, :cc, :axles, :act, :valid_from, :valid_until]

    @type t :: %__MODULE__{
            floor: String.t(),
            ccd: String.t(),
            cc: String.t(),
            axles: pos_integer(),
            act: String.t(),
            valid_from: String.t(),
            valid_until: String.t()
          }
  end

  @function "freight.calculate"
  @distance ~r/\A(?<whole>[0-9]{1,6})(?:\.(?<places>[0-9]{1,3}))?\z/
  # One cent, in the unit of the exact sum: 0.001 km x R$ 0.0001 x 0.01.
  @cent 10 ** 7

  @doc """
  The minimum price of the trip, by the ANTT table in force on the day (freight.R3, freight.R6).
  The toll is not part of it and is paid on top.
  Errors: `invalid_input` for a bad `date`, `out_of_range` for a day with no official table in this version,
  `invalid_argument` for any other bad field.
  """
  @spec calculate(term()) :: {:ok, Result.t()} | {:error, Error.t()}
  def calculate(%Input{} = input) do
    with :ok <- check_date(input.date),
         {:ok, loaded} <- loaded_metres(input.distance_km),
         {:ok, empty} <- empty_metres(input.empty_return_km),
         {:ok, row} <- row_for(input) do
      {:ok, result(row, loaded, empty)}
    end
  end

  def calculate(_other), do: bad("fields", "freight.R1", "fields must be a Freight.Input")

  @doc "Like `calculate/1`, raising on error."
  @spec calculate!(term()) :: Result.t()
  def calculate!(fields) do
    fields
    |> calculate()
    |> Error.unwrap!()
  end

  defp check_date(date) do
    if IsoDate.parse_day(date) do
      :ok
    else
      message = "#{@function}: date is not a real YYYY-MM-DD day"
      {:error, Error.new(:invalid_input, @function, message, "freight.R1")}
    end
  end

  defp loaded_metres(value) do
    case metres_of(value) do
      metres when metres in [nil, 0] ->
        bad("distanceKm", "freight.R2", "distanceKm must be above zero, like 123.4")

      metres ->
        {:ok, metres}
    end
  end

  defp empty_metres(nil), do: {:ok, 0}

  defp empty_metres(value) do
    case metres_of(value) do
      nil -> bad("emptyReturnKm", "freight.R2", "emptyReturnKm must be like 123.4")
      metres -> {:ok, metres}
    end
  end

  # A distance in metres (R2), or nil when it is not one.
  defp metres_of(value) when is_binary(value) do
    case Regex.named_captures(@distance, value) do
      %{"whole" => whole, "places" => places} ->
        String.to_integer(whole <> String.pad_trailing(places, 3, "0"))

      nil ->
        nil
    end
  end

  defp metres_of(_value), do: nil

  # The coefficients in force on the day for the vehicle and the cargo, checked in the order R3, R4, R5.
  defp row_for(%Input{} = input) do
    with {:ok, in_force} <- in_force(input.date),
         :ok <- check_axles(input.axles),
         {:ok, of_table} <-
           matching(in_force, 3, input.table, "table", "table must be A, B, C or D"),
         {:ok, of_cargo} <- matching(of_table, 4, input.cargo, "cargo", "unknown cargo type") do
      {:ok, nearest(of_cargo, input.axles)}
    end
  end

  # ISO dates of four-digit years sort as text.
  defp in_force(date) do
    case Enum.filter(FreightFreight.rows(), fn [from, until | _rest] ->
           from <= date and date <= until
         end) do
      [] ->
        message = "#{@function}: no official table for this date in this version"
        {:error, Error.new(:out_of_range, @function, message, "freight.R3")}

      rows ->
        {:ok, rows}
    end
  end

  defp check_axles(axles) when is_integer(axles) and axles >= 2, do: :ok

  defp check_axles(_axles),
    do: bad("axles", "freight.R4", "axles must be a whole number, 2 or more")

  # From fewer to more axles: the last column up to the count asked, or else the first one (R4).
  defp nearest([first | _rest] = rows, axles) do
    rows
    |> Enum.reverse()
    |> Enum.find(first, fn row ->
      column =
        row
        |> Enum.at(5)
        |> String.to_integer()

      column <= axles
    end)
  end

  defp matching(rows, index, value, field, message) do
    case Enum.filter(rows, &(Enum.at(&1, index) == value)) do
      [] -> bad(field, "freight.R5", message)
      found -> {:ok, found}
    end
  end

  # R6 in exact integers, then R7: only the final amount is rounded, half up.
  defp result([valid_from, valid_until, act, _table, _cargo, column, ccd, cc], loaded, empty) do
    sum = (loaded * 100 + empty * 92) * units(ccd) + units(cc) * @cent
    cents = div(sum + div(@cent, 2), @cent)

    {whole, fraction} =
      cents
      |> Integer.to_string()
      |> String.split_at(-2)

    %Result{
      floor: "#{whole}.#{fraction}",
      ccd: ccd,
      cc: cc,
      axles: String.to_integer(column),
      act: act,
      valid_from: valid_from,
      valid_until: valid_until
    }
  end

  # A coefficient of the table without its point: "8.2316" is 82316.
  defp units(decimal) do
    decimal
    |> String.replace(".", "")
    |> String.to_integer()
  end

  defp bad(field, rule, message),
    do: {:error, Error.bad_argument(@function, field, rule, "#{@function}: #{message}")}
end
