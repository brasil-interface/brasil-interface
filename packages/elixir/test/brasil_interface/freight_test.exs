defmodule BrasilInterface.FreightTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.Freight
  alias BrasilInterface.Registry

  @trip %Freight.Input{
    date: "2026-10-15",
    table: "A",
    cargo: "granel_solido",
    axles: 7,
    distance_km: "300"
  }

  @result %Freight.Result{
    floor: "3289.82",
    ccd: "8.2316",
    cc: "820.34",
    axles: 7,
    act: "Portaria SUROC nº 22/2026",
    valid_from: "2026-09-30",
    valid_until: "2027-01-20"
  }

  defp calculate!(patch) do
    @trip
    |> struct!(patch)
    |> Freight.calculate!()
  end

  test "gives the floor and the coefficients used (R6)" do
    assert Freight.calculate(@trip) == {:ok, @result}
    assert Freight.calculate!(@trip) == @result
  end

  test "adds 92% of the distance cost of an empty return (R6)" do
    assert calculate!(empty_return_km: "300").floor == "5561.74"
    assert calculate!(empty_return_km: "0").floor == "3289.82"
    assert calculate!(empty_return_km: nil).floor == "3289.82"
  end

  test "rounds a tie up (R7)" do
    assert calculate!(axles: 3, distance_km: "30").floor == "709.91"
  end

  test "uses the next lower axle column (R4)" do
    assert calculate!(axles: 8).axles == 7
    assert calculate!(axles: 12).axles == 9
    assert calculate!(table: "B", axles: 3).axles == 4
    assert calculate!(cargo: "carga_granel_pressurizada").axles == 6
  end

  test "uses the table on its first and last day (R3)" do
    assert calculate!(date: "2026-09-30") == @result
    assert calculate!(date: "2027-01-20") == @result
  end

  test "refuses a bad field with its kind, rule and name" do
    for {patch, kind, rule, field} <- [
          {[date: "2026-02-30"], :invalid_input, "freight.R1", nil},
          {[date: nil], :invalid_input, "freight.R1", nil},
          {[distance_km: "0"], :invalid_argument, "freight.R2", "distanceKm"},
          {[distance_km: 300], :invalid_argument, "freight.R2", "distanceKm"},
          {[distance_km: "300\n"], :invalid_argument, "freight.R2", "distanceKm"},
          {[empty_return_km: "-1"], :invalid_argument, "freight.R2", "emptyReturnKm"},
          {[date: "2026-09-29"], :out_of_range, "freight.R3", nil},
          {[date: "2027-01-21"], :out_of_range, "freight.R3", nil},
          {[axles: 1], :invalid_argument, "freight.R4", "axles"},
          {[axles: 2.5], :invalid_argument, "freight.R4", "axles"},
          {[table: "E"], :invalid_argument, "freight.R5", "table"},
          {[cargo: "madeira"], :invalid_argument, "freight.R5", "cargo"}
        ] do
      input = struct!(@trip, patch)

      assert {:error,
              %Error{kind: ^kind, function: "freight.calculate", rule: ^rule, field: ^field}} =
               Freight.calculate(input)
    end

    assert_raise Error, fn -> calculate!(axles: 1) end
  end

  test "refuses anything that is not the record" do
    for bad <- [nil, "trip", [], %{}] do
      assert {:error, %Error{kind: :invalid_argument, rule: "freight.R1", field: "fields"}} =
               Freight.calculate(bad)
    end
  end

  test "registry dispatches freight functions" do
    assert {:ok, {call, 1, []}} = Registry.fetch("freight.calculate")

    fields = %{
      "date" => "2026-10-15",
      "table" => "A",
      "cargo" => "granel_solido",
      "axles" => 7,
      "distanceKm" => "300"
    }

    assert call.([fields], []) == {:ok, @result}

    error = assert_raise Error, fn -> call.([Map.put(fields, "axels", 7)], []) end
    assert %Error{kind: :invalid_argument, rule: "C-OPT-1", field: "axels"} = error

    assert Registry.Freight.fetch("freight.other") == :error
  end
end
