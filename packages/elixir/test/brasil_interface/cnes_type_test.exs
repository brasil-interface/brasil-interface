defmodule BrasilInterface.CnesTypeTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.CnesType
  alias BrasilInterface.CnesType.Info
  alias BrasilInterface.Registry

  test "valid? accepts 1- or 2-digit codes from the table, with leading and trailing whitespace" do
    for v <- ["01", "02", "22", "73", "85", "1", "2", "4", "5", "7", " 01 ", "\n73\n", " 1 "] do
      assert CnesType.valid?(v), inspect(v)
    end
  end

  test "valid? counts the 256 code points before trimming" do
    assert CnesType.valid?("01" <> String.duplicate(" ", 254))
    refute CnesType.valid?("01" <> String.duplicate(" ", 255))
    assert CnesType.valid?("1" <> String.duplicate(" ", 255))
    refute CnesType.valid?("01" <> String.duplicate(" ", 253) <> "😀")
  end

  test "valid? rejects unknown codes, wrong shapes, non-ASCII digits, and non-strings" do
    for v <- [
          "00",
          "03",
          "06",
          "99",
          "0",
          "3",
          "6",
          "9",
          "",
          "   ",
          "001",
          "0 1",
          "1a",
          "A1",
          "01.",
          "０１",
          "٠١",
          "１",
          nil,
          1,
          22,
          ["01"]
        ] do
      refute CnesType.valid?(v), inspect(v)
      assert CnesType.get(v) == nil, inspect(v)
    end
  end

  test "get returns the canonical 2-digit code and verbatim description" do
    assert CnesType.get("01") == %Info{code: "01", description: "POSTO DE SAUDE"}
    assert CnesType.get("1") == %Info{code: "01", description: "POSTO DE SAUDE"}
    assert CnesType.get(" 01 ") == %Info{code: "01", description: "POSTO DE SAUDE"}
    assert CnesType.get(" 5 ") == %Info{code: "05", description: "HOSPITAL GERAL"}
    assert CnesType.get("7") == %Info{code: "07", description: "HOSPITAL ESPECIALIZADO"}
    assert CnesType.get("22") == %Info{code: "22", description: "CONSULTORIO ISOLADO"}
    assert CnesType.get("73") == %Info{code: "73", description: "PRONTO ATENDIMENTO"}
    assert CnesType.get("85") == %Info{code: "85", description: "CENTRO DE IMUNIZACAO"}
  end

  test "list returns all 39 records in ascending code order" do
    items = CnesType.list()

    assert length(items) == 39
    assert hd(items) == %Info{code: "01", description: "POSTO DE SAUDE"}
    assert List.last(items) == %Info{code: "85", description: "CENTRO DE IMUNIZACAO"}
    codes = Enum.map(items, & &1.code)
    assert codes == Enum.sort(codes)
  end

  test "registry: cnesType.isValid, cnesType.get, and cnesType.list call their domain" do
    checks = [
      {"cnesType.isValid", ["01"], CnesType.valid?("01")},
      {"cnesType.get", ["7"], CnesType.get("7")},
      {"cnesType.list", [], CnesType.list()}
    ]

    for {id, args, expected} <- checks do
      assert {:ok, {call, _params, []}} = Registry.fetch(id)
      assert call.(args, []) == expected, id
    end

    assert Registry.fetch("cnesType.nope") == :error
  end
end
