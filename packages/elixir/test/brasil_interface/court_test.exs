defmodule BrasilInterface.CourtTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Court
  alias BrasilInterface.Court.Info

  test "get finds a code with separators at any place" do
    for v <- ["8.26", "826", "8-26", " 8 26 ", "8..26", "826" <> String.duplicate(" ", 253)] do
      assert Court.valid?(v), inspect(v)

      assert Court.get(v) == %Info{
               code: "826",
               branch: "8",
               court: "26",
               acronym: "TJSP",
               name: "Tribunal de Justiça de São Paulo"
             }
    end
  end

  test "get follows the annex order of the states" do
    assert %Info{acronym: "TRE-SE"} = Court.get("6.25")
    assert %Info{acronym: "TRE-SP"} = Court.get("6.26")
  end

  test "get is nil for anything else" do
    over = "826" <> String.duplicate(" ", 254)

    for v <- ["4.07", "6.90", "8.28", "9.14", "8/26", "82", "8260", "８２６", "", over, nil, 826] do
      refute Court.valid?(v), inspect(v)
      assert Court.get(v) == nil, inspect(v)
    end
  end

  test "list gives the 107 codes in order" do
    codes = Enum.map(Court.list(), & &1.code)
    assert length(codes) == 107
    assert codes == Enum.sort(codes)
  end
end
