defmodule BrasilInterface.MdfeKeyTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.MdfeKey

  @valid "35260747300005000101580010000000011000000014"
  @cte "35260747300005000101570010000000011000000010"
  @nfe "35260747300005000101550010000000011000000013"
  @cnpj_letters "35260712ABC34501DE35580010000000011100000009"
  @lower_letters "35260712abc34501de35580010000000011100000009"
  @long String.duplicate("0", 257)
  @fields %{
    uf: "35",
    year_month: "2026-07",
    issuer: "47300005000101",
    series: "1",
    number: "1",
    emission_type: "1",
    numeric_code: "00000001"
  }

  test "valid? checks the shape, the model and the check digit, and gives false for a bad value" do
    assert MdfeKey.valid?(@valid)
    assert MdfeKey.valid?(" 3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014 ")
    assert MdfeKey.valid?(@lower_letters)
    assert MdfeKey.valid?(@cnpj_letters)
    refute MdfeKey.valid?("35260747300005000101580010000000011000000015")
    refute MdfeKey.valid?(@cte)
    refute MdfeKey.valid?(@nfe)
    refute MdfeKey.valid?("3526074730000500010158001000000001100000001")
    refute MdfeKey.valid?("A5260747300005000101580010000000011000000014")
    refute MdfeKey.valid?("3526-0747300005000101580010000000011000000014")
    refute MdfeKey.valid?("3526074730000500010158001000000001100000001é")
    refute MdfeKey.valid?(nil)
    refute MdfeKey.valid?(35_260_747_300_005)
    refute MdfeKey.valid?(<<0xFF, 0xFE>>)
    refute MdfeKey.valid?(@long)
  end

  test "format groups the 44 characters, and parse gives the canonical form, with no check on the digit" do
    assert MdfeKey.format(@valid) ==
             {:ok, "3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014"}

    assert MdfeKey.format("35260747300005000101580010000000011000000015") ==
             {:ok, "3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0015"}

    assert MdfeKey.parse(" 3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014 ") ==
             {:ok, @valid}

    assert MdfeKey.parse("35260712abc34501de35580010000000011100000009") == {:ok, @cnpj_letters}
  end

  test "an error names the rule that failed: a symbol R2, a letter or digit in the wrong place R4, a wrong model R5, a wrong length R1" do
    assert {:error, %Error{kind: :invalid_input, function: "mdfeKey.format", rule: "mdfeKey.R1"}} =
             MdfeKey.format("3526074730000500010158001000000001100000001")

    assert {:error, %Error{kind: :invalid_input, rule: "mdfeKey.R2"}} =
             MdfeKey.parse("3526-0747300005000101580010000000011000000014")

    assert {:error, %Error{kind: :invalid_input, rule: "mdfeKey.R2"}} =
             MdfeKey.parse("３5260747300005000101580010000000011000000014")

    assert {:error, %Error{kind: :invalid_input, rule: "mdfeKey.R2"}} =
             MdfeKey.parse("é5260747300005000101580010000000011000000014")

    assert {:error, %Error{kind: :invalid_input, rule: "mdfeKey.R4"}} =
             MdfeKey.parse("A5260747300005000101580010000000011000000014")

    assert {:error, %Error{kind: :invalid_input, function: "mdfeKey.parse", rule: "mdfeKey.R5"}} =
             MdfeKey.parse(@nfe)

    assert {:error, %Error{kind: :invalid_input, rule: "mdfeKey.R5"}} = MdfeKey.parse(@cte)

    assert {:error, %Error{kind: :invalid_input, rule: "mdfeKey.R1"}} =
             MdfeKey.parse("350260747300005000101580010000000011000000014")

    assert {:error, %Error{kind: :invalid_input, rule: "mdfeKey.R1"}} = MdfeKey.parse(nil)
    assert {:error, %Error{kind: :invalid_input, rule: "mdfeKey.R1"}} = MdfeKey.parse("")
    assert {:error, %Error{kind: :invalid_input, rule: "mdfeKey.R1"}} = MdfeKey.parse(<<0xFF>>)
  end

  test "get_info gives the fields of a valid key, with the year read as 20AA" do
    assert {:ok, info} = MdfeKey.get_info(@valid)

    assert info == %MdfeKey.Info{
             uf: "35",
             year_month: "2026-07",
             issuer: "47300005000101",
             model: "58",
             series: "001",
             number: "000000001",
             emission_type: "1",
             numeric_code: "00000001",
             check_digit: "4"
           }

    assert {:ok, %MdfeKey.Info{issuer: "12ABC34501DE35", numeric_code: "10000000"}} =
             MdfeKey.get_info(@cnpj_letters)
  end

  test "get_info of a wrong check digit is invalid_check_digit" do
    bad = "35260747300005000101580010000000011000000015"

    assert {:error,
            %Error{
              kind: :invalid_check_digit,
              function: "mdfeKey.getInfo",
              rule: "mdfeKey.R6"
            }} = MdfeKey.get_info(bad)

    assert {:error, %Error{kind: :invalid_input, rule: "mdfeKey.R5"}} = MdfeKey.get_info(@cte)
  end

  test "build pads the fields and computes the digit, with no model field" do
    assert MdfeKey.build(@fields) == {:ok, @valid}

    assert MdfeKey.build(%{
             @fields
             | issuer: "172.868.097-25",
               series: "920",
               numeric_code: "10000000"
           }) ==
             {:ok, "35260700017286809725589200000000011100000002"}
  end

  test "build takes the issuer as a CNPJ or a CPF, masked or not" do
    assert {:ok, key} = MdfeKey.build(%{@fields | issuer: "47.300.005/0001-01"})
    assert {:ok, %MdfeKey.Info{issuer: "47300005000101"}} = MdfeKey.get_info(key)

    assert {:ok, key} = MdfeKey.build(%{@fields | issuer: "12.abc.345/01de-35"})
    assert {:ok, %MdfeKey.Info{issuer: "12ABC34501DE35"}} = MdfeKey.get_info(key)

    assert {:ok, key} = MdfeKey.build(%{@fields | issuer: "00017286809725", emission_type: "3"})
    assert {:ok, %MdfeKey.Info{issuer: "00017286809725"}} = MdfeKey.get_info(key)
  end

  test "build names the first wrong field, with its rule and its spec name" do
    for {field, value, rule, name} <- [
          {:uf, "20", "mdfeKey.R12", "uf"},
          {:year_month, "2011-12", "mdfeKey.R13", "yearMonth"},
          {:year_month, "2026-00", "mdfeKey.R13", "yearMonth"},
          {:issuer, "00000000000000", "mdfeKey.R14", "issuer"},
          {:issuer, "00117286809725", "mdfeKey.R14", "issuer"},
          {:series, "1000", "mdfeKey.R15", "series"},
          {:number, "0", "mdfeKey.R15", "number"},
          {:emission_type, "4", "mdfeKey.R16", "emissionType"},
          {:emission_type, "", "mdfeKey.R16", "emissionType"},
          {:numeric_code, "x", "mdfeKey.R17", "numericCode"},
          {:issuer, "17286809725", "mdfeKey.R18", "series"},
          {:series, "920", "mdfeKey.R18", "series"},
          {:series, "969", "mdfeKey.R18", "series"},
          {:number, 1, "mdfeKey.R11", "number"},
          {:uf, nil, "mdfeKey.R11", "uf"}
        ] do
      fields = Map.put(@fields, field, value)

      assert {:error,
              %Error{
                kind: :invalid_argument,
                function: "mdfeKey.build",
                rule: ^rule,
                field: ^name
              }} = MdfeKey.build(fields)
    end
  end

  test "build refuses a value that is not a record" do
    assert {:error, %Error{kind: :invalid_argument, rule: "mdfeKey.R11", field: "fields"}} =
             MdfeKey.build(nil)
  end

  test "the ! functions return the value alone, and raise the error" do
    assert MdfeKey.format!(@valid) == elem(MdfeKey.format(@valid), 1)
    assert MdfeKey.parse!(@valid) == @valid
    assert %MdfeKey.Info{issuer: "47300005000101"} = MdfeKey.get_info!(@valid)
    assert MdfeKey.build!(@fields) == @valid

    for call <- [&MdfeKey.format!/1, &MdfeKey.parse!/1, &MdfeKey.get_info!/1, &MdfeKey.build!/1] do
      assert_raise Error, fn -> call.("1") end
    end
  end
end
