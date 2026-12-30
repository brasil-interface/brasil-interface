defmodule BrasilInterface.CteKeyTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.CteKey
  alias BrasilInterface.Error

  @valid "35260747300005000101570010000000011000000010"
  @gtve "35260747300005000101640010000000012000000010"
  @cte_os "35260747300005000101670010000000011000000013"
  @mdfe "35260747300005000101580010000000011000000014"
  @nfe "35260747300005000101550010000000011000000013"
  @cnpj_letters "35260712ABC34501DE35570010000000011100000005"
  @lower_letters "35260712abc34501de35570010000000011100000005"
  @long String.duplicate("0", 257)
  @fields %{
    uf: "35",
    year_month: "2026-07",
    issuer: "47300005000101",
    model: "57",
    series: "1",
    number: "1",
    emission_type: "1",
    numeric_code: "00000001"
  }

  test "valid? checks the shape, the model and the check digit, and gives false for a bad value" do
    assert CteKey.valid?(@valid)
    assert CteKey.valid?(@gtve)
    assert CteKey.valid?(@cte_os)
    assert CteKey.valid?(" 3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010 ")
    assert CteKey.valid?(@lower_letters)
    assert CteKey.valid?(@cnpj_letters)
    refute CteKey.valid?("35260747300005000101570010000000011000000011")
    refute CteKey.valid?(@mdfe)
    refute CteKey.valid?(@nfe)
    refute CteKey.valid?("3526074730000500010157001000000001100000001")
    refute CteKey.valid?("A5260747300005000101570010000000011000000010")
    refute CteKey.valid?("3526-0747300005000101570010000000011000000010")
    refute CteKey.valid?("3526074730000500010157001000000001100000001é")
    refute CteKey.valid?(nil)
    refute CteKey.valid?(35_260_747_300_005)
    refute CteKey.valid?(<<0xFF, 0xFE>>)
    refute CteKey.valid?(@long)
  end

  test "format groups the 44 characters, and parse gives the canonical form, with no check on the digit" do
    assert CteKey.format(@valid) ==
             {:ok, "3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010"}

    assert CteKey.format("35260747300005000101570010000000011000000011") ==
             {:ok, "3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0011"}

    assert CteKey.parse(" 3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010 ") ==
             {:ok, @valid}

    assert CteKey.parse("35260712abc34501de35570010000000011100000005") == {:ok, @cnpj_letters}
  end

  test "an error names the rule that failed: a symbol R2, a letter or digit in the wrong place R4, a wrong model R5, a wrong length R1" do
    assert {:error, %Error{kind: :invalid_input, function: "cteKey.format", rule: "cteKey.R1"}} =
             CteKey.format("3526074730000500010157001000000001100000001")

    assert {:error, %Error{kind: :invalid_input, rule: "cteKey.R2"}} =
             CteKey.parse("3526-0747300005000101570010000000011000000010")

    assert {:error, %Error{kind: :invalid_input, rule: "cteKey.R2"}} =
             CteKey.parse("３5260747300005000101570010000000011000000010")

    assert {:error, %Error{kind: :invalid_input, rule: "cteKey.R2"}} =
             CteKey.parse("é5260747300005000101570010000000011000000010")

    assert {:error, %Error{kind: :invalid_input, rule: "cteKey.R4"}} =
             CteKey.parse("A5260747300005000101570010000000011000000010")

    assert {:error, %Error{kind: :invalid_input, function: "cteKey.parse", rule: "cteKey.R5"}} =
             CteKey.parse(@nfe)

    assert {:error, %Error{kind: :invalid_input, rule: "cteKey.R5"}} = CteKey.parse(@mdfe)

    assert {:error, %Error{kind: :invalid_input, rule: "cteKey.R1"}} =
             CteKey.parse("350260747300005000101570010000000011000000010")

    assert {:error, %Error{kind: :invalid_input, rule: "cteKey.R1"}} = CteKey.parse(nil)
    assert {:error, %Error{kind: :invalid_input, rule: "cteKey.R1"}} = CteKey.parse("")
    assert {:error, %Error{kind: :invalid_input, rule: "cteKey.R1"}} = CteKey.parse(<<0xFF>>)
  end

  test "get_info gives the fields of a valid key, with the year read as 20AA" do
    assert {:ok, info} = CteKey.get_info(@valid)

    assert info == %CteKey.Info{
             uf: "35",
             year_month: "2026-07",
             issuer: "47300005000101",
             model: "57",
             series: "001",
             number: "000000001",
             emission_type: "1",
             numeric_code: "00000001",
             check_digit: "0"
           }

    assert {:ok, %CteKey.Info{issuer: "12ABC34501DE35", emission_type: "1"}} =
             CteKey.get_info(@cnpj_letters)

    assert {:ok, %CteKey.Info{model: "64", emission_type: "2"}} = CteKey.get_info(@gtve)
  end

  test "get_info of a wrong check digit is invalid_check_digit" do
    bad = "35260747300005000101570010000000011000000011"

    assert {:error,
            %Error{
              kind: :invalid_check_digit,
              function: "cteKey.getInfo",
              rule: "cteKey.R6"
            }} = CteKey.get_info(bad)

    assert {:error, %Error{kind: :invalid_input, rule: "cteKey.R5"}} = CteKey.get_info(@mdfe)
  end

  test "build pads the fields and computes the digit, for each model" do
    assert CteKey.build(@fields) == {:ok, @valid}

    assert CteKey.build(%{@fields | model: "64", emission_type: "2"}) ==
             {:ok, "35260747300005000101640010000000012000000010"}

    assert CteKey.build(%{@fields | model: "67", emission_type: "5"}) ==
             {:ok, "35260747300005000101670010000000015000000016"}

    assert CteKey.build(%{@fields | series: "920", number: "000000001", numeric_code: "10000000"}) ==
             {:ok, "35260747300005000101579200000000011100000000"}
  end

  test "build takes the issuer as a CNPJ or a CPF, masked or not" do
    assert {:ok, key} = CteKey.build(%{@fields | issuer: "47.300.005/0001-01"})
    assert {:ok, %CteKey.Info{issuer: "47300005000101"}} = CteKey.get_info(key)

    assert {:ok, key} = CteKey.build(%{@fields | issuer: "12.abc.345/01de-35"})
    assert {:ok, %CteKey.Info{issuer: "12ABC34501DE35"}} = CteKey.get_info(key)

    assert {:ok, key} = CteKey.build(%{@fields | issuer: "172.868.097-25"})
    assert {:ok, %CteKey.Info{issuer: "00017286809725"}} = CteKey.get_info(key)

    assert {:ok, key} = CteKey.build(%{@fields | issuer: "00017286809725"})
    assert {:ok, %CteKey.Info{issuer: "00017286809725"}} = CteKey.get_info(key)
  end

  test "build names the first wrong field, with its rule and its spec name" do
    for {field, value, rule, name} <- [
          {:uf, "20", "cteKey.R12", "uf"},
          {:year_month, "2008-12", "cteKey.R13", "yearMonth"},
          {:year_month, "2026-13", "cteKey.R13", "yearMonth"},
          {:issuer, "00000000000000", "cteKey.R14", "issuer"},
          {:issuer, "00117286809725", "cteKey.R14", "issuer"},
          {:model, "55", "cteKey.R5", "model"},
          {:model, "toString", "cteKey.R5", "model"},
          {:series, "1000", "cteKey.R15", "series"},
          {:number, "000", "cteKey.R15", "number"},
          {:emission_type, "2", "cteKey.R16", "emissionType"},
          {:emission_type, "", "cteKey.R16", "emissionType"},
          {:emission_type, "13", "cteKey.R16", "emissionType"},
          {:numeric_code, "1", "cteKey.R17", "numericCode"},
          {:number, 1, "cteKey.R11", "number"},
          {:uf, nil, "cteKey.R11", "uf"}
        ] do
      fields = Map.put(@fields, field, value)

      assert {:error,
              %Error{kind: :invalid_argument, function: "cteKey.build", rule: ^rule, field: ^name}} =
               CteKey.build(fields)
    end
  end

  test "build refuses a value that is not a record" do
    assert {:error, %Error{kind: :invalid_argument, rule: "cteKey.R11", field: "fields"}} =
             CteKey.build(nil)
  end

  test "the ! functions return the value alone, and raise the error" do
    assert CteKey.format!(@valid) == elem(CteKey.format(@valid), 1)
    assert CteKey.parse!(@valid) == @valid
    assert %CteKey.Info{issuer: "47300005000101"} = CteKey.get_info!(@valid)
    assert CteKey.build!(@fields) == @valid

    for call <- [&CteKey.format!/1, &CteKey.parse!/1, &CteKey.get_info!/1, &CteKey.build!/1] do
      assert_raise Error, fn -> call.("1") end
    end
  end
end
