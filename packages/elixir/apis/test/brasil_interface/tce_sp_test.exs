# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.TceSpTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Wire
  alias BrasilInterface.TceSp
  alias BrasilInterface.TceSp.RevenueQuery

  test "validates queries before any request" do
    cases = [
      {"nope", "query"},
      {%RevenueQuery{municipality: 123, year: 2024, month: 1}, "municipality"},
      {%RevenueQuery{municipality: String.duplicate("a", 257), year: 2024, month: 1},
       "municipality"},
      {%RevenueQuery{municipality: "../admin", year: 2024, month: 1}, "municipality"},
      {%RevenueQuery{municipality: "alfa", year: "2024", month: 1}, "year"},
      {%RevenueQuery{municipality: "alfa", year: 2101, month: 1}, "year"},
      {%RevenueQuery{municipality: "alfa", year: 2024, month: 13}, "month"}
    ]

    for {query, field} <- cases do
      assert {:error, %Error{kind: :invalid_argument, field: ^field, rule: "tceSp.R2"}} =
               TceSp.list_revenues(query)
    end
  end

  test "refuses a bad JSON query before any request" do
    fun = "tceSp.listRevenues"
    assert_raise Error, fn -> Wire.record(fun, RevenueQuery, %{"extra" => 1}) end

    for {json, field} <- [
          {"nope", "query"},
          {%{"municipality" => "alfa", "year" => 2024}, "month"}
        ] do
      query = Wire.record(fun, RevenueQuery, json)

      assert {:error, %Error{field: ^field, rule: "tceSp.R2"}} = TceSp.list_revenues(query)
    end
  end
end
