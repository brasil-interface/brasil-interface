# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.TransferegovTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Transferegov
  alias BrasilInterface.Transferegov.ActionPlanQuery

  test "list_action_plans! raises on invalid query" do
    assert_raise Error, fn -> Transferegov.list_action_plans!(%ActionPlanQuery{year: 2019}) end
  end

  test "rejects non-struct query and invalid field values" do
    for {query, field} <- [
          {%{}, "query"},
          {%ActionPlanQuery{year: "2024"}, "year"},
          {%ActionPlanQuery{year: 2024.5}, "year"},
          {%ActionPlanQuery{year: 2019}, "year"},
          {%ActionPlanQuery{beneficiary_cnpj: 123}, "beneficiaryCnpj"},
          {%ActionPlanQuery{beneficiary_cnpj: <<0xC3>>}, "beneficiaryCnpj"},
          {%ActionPlanQuery{beneficiary_cnpj: String.duplicate("x", 257)}, "beneficiaryCnpj"},
          {%ActionPlanQuery{page: 0}, "page"}
        ] do
      assert {:error, %Error{kind: :invalid_argument, field: ^field, rule: "transferegov.R1"}} =
               Transferegov.list_action_plans(query)
    end
  end

  test "accepts whole-valued float year before checking later field" do
    assert {:error, %Error{kind: :invalid_argument, field: "page", rule: "transferegov.R1"}} =
             Transferegov.list_action_plans(%ActionPlanQuery{year: 2024.0, page: 0})
  end
end
