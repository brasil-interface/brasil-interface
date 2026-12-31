# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.AneelTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Aneel
  alias BrasilInterface.Aneel.DatasetSearchQuery
  alias BrasilInterface.Aneel.DatasetSummary
  alias BrasilInterface.Aneel.TariffFlag
  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Wire

  test "validates page and query before network" do
    assert {:error, %{kind: :invalid_argument, field: "page"}} = Aneel.list_tariff_flags(0)
    assert {:error, %{kind: :invalid_argument, field: "query"}} = Aneel.search_datasets("bad")

    assert {:error, %{kind: :invalid_argument, field: "query"}} =
             Aneel.search_datasets(%DatasetSearchQuery{query: "   "})

    assert {:error, %{kind: :invalid_argument, field: "query"}} =
             Aneel.search_datasets(%DatasetSearchQuery{query: String.duplicate("a", 257)})

    assert {:error, %{kind: :invalid_input, field: "query"}} =
             Aneel.search_datasets(%DatasetSearchQuery{query: 42})

    assert {:error, %{kind: :invalid_argument, field: "page"}} =
             Aneel.search_datasets(%DatasetSearchQuery{query: "energia", page: 0})
  end

  test "rejects malformed tariff flags, datasets, and non-map wire records" do
    assert_raise Error, fn -> TariffFlag.read("aneel.listTariffFlags", "bad") end

    assert_raise Error, fn ->
      DatasetSummary.read("aneel.searchDatasets", "bad")
    end

    assert_raise Error, fn ->
      DatasetSummary.read("aneel.searchDatasets", %{
        "id" => "1",
        "name" => "a",
        "title" => "b",
        "notes" => 1
      })
    end

    assert Wire.record("aneel.searchDatasets", DatasetSearchQuery, "bad") == "bad"
  end
end
