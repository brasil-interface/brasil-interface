# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.IpeadataTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Ipeadata
  alias BrasilInterface.Ipeadata.SeriesValue

  test "rejects empty code and bad options before any request" do
    assert {:error, %{kind: :invalid_argument}} = Ipeadata.get_metadata("")
    assert {:error, %{kind: :invalid_argument}} = Ipeadata.get_values("S", timeout: 0)
  end

  test "expands scientific notation and handles null" do
    raw = %{
      "SERCODIGO" => "S",
      "VALDATA" => "1979-12-01T00:00:00-02:00",
      "VALVALOR" => {:number, "7.6183E-09"},
      "NIVNOME" => "",
      "TERCODIGO" => ""
    }

    assert %SeriesValue{date: "1979-12-01", value: "0.0000000076183"} =
             SeriesValue.read("ipeadata.getValues", raw)

    assert %SeriesValue{value: "0"} =
             SeriesValue.read("ipeadata.getValues", %{raw | "VALVALOR" => {:number, "-0.0"}})

    assert %SeriesValue{value: nil} =
             SeriesValue.read("ipeadata.getValues", %{raw | "VALVALOR" => nil})
  end
end
