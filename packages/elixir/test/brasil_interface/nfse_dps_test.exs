defmodule BrasilInterface.NfseDpsTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.NfseDps
  alias BrasilInterface.Registry

  @cnpj_id "DPS355030824730000500010100001000000000000001"
  @alnum_id "DPS3550308212ABC34501DE3500001000000000000001"
  @cpf_id "DPS355030810001234567890900001000000000000001"

  test "valid_id? checks the pattern and normalises ASCII spaces and case" do
    assert NfseDps.valid_id?(@cnpj_id)
    assert NfseDps.valid_id?(@alnum_id)
    assert NfseDps.valid_id?(@cpf_id)
    assert NfseDps.valid_id?(" " <> String.downcase(@alnum_id) <> " ")
    assert NfseDps.valid_id?("DPS 3550308 247300005000101 00001 000000000000001")

    refute NfseDps.valid_id?("")
    refute NfseDps.valid_id?("DPS355030811111234567890900001000000000000001")
    refute NfseDps.valid_id?("NFS355030824730000500010100001000000000000001")
    refute NfseDps.valid_id?("DPS355030834730000500010100001000000000000001")
    short = String.slice(@cnpj_id, 0, 44)
    refute NfseDps.valid_id?(short)
    refute NfseDps.valid_id?(@cnpj_id <> "0")
    refute NfseDps.valid_id?(nil)
    refute NfseDps.valid_id?(<<0xFF>>)
    refute NfseDps.valid_id?(@cnpj_id <> String.duplicate(" ", 212))
  end

  test "parse_id returns fields and strips the 000 prefix for CPF" do
    assert NfseDps.parse_id(@cnpj_id) ==
             {:ok,
              %NfseDps.Info{
                municipality_code: "3550308",
                insc_type: "2",
                insc: "47300005000101",
                series: "00001",
                number: "000000000000001"
              }}

    lower = String.downcase(@alnum_id)

    assert %NfseDps.Info{insc: "12ABC34501DE35"} = NfseDps.parse_id!(lower)

    assert NfseDps.parse_id(@cpf_id) ==
             {:ok,
              %NfseDps.Info{
                municipality_code: "3550308",
                insc_type: "1",
                insc: "12345678909",
                series: "00001",
                number: "000000000000001"
              }}
  end

  test "parse_id returns invalid_input with rule nfseDps.R1 and parse_id! raises" do
    for bad <- ["", "bad", "NFS" <> String.slice(@cnpj_id, 3, 42), nil, <<0xFF>>] do
      assert {:error,
              %Error{kind: :invalid_input, function: "nfseDps.parseId", rule: "nfseDps.R1"}} =
               NfseDps.parse_id(bad)
    end

    assert_raise Error, fn -> NfseDps.parse_id!("bad") end
  end

  test "build_id trims, folds ASCII case, and zero-pads fields" do
    assert NfseDps.build_id(%NfseDps.IdInput{
             municipality_code: "3550308",
             insc_type: "2",
             insc: "47300005000101",
             series: "1",
             number: "1"
           }) == {:ok, @cnpj_id}

    assert NfseDps.build_id(%NfseDps.IdInput{
             municipality_code: "\u00A03550308 ",
             insc_type: " 2 ",
             insc: " 12abc34501de35 ",
             series: " 1 ",
             number: " 1 "
           }) == {:ok, @alnum_id}

    assert NfseDps.build_id!(%NfseDps.IdInput{
             municipality_code: "3550308",
             insc_type: "1",
             insc: "12345678909",
             series: "1",
             number: "1"
           }) == @cpf_id
  end

  test "build_id returns invalid_input with rule nfseDps.R3 and build_id! raises" do
    cases = [
      {"355030", "2", "47300005000101", "1", "1"},
      {nil, "2", "47300005000101", "1", "1"},
      {<<0xFF>>, "2", "47300005000101", "1", "1"},
      {"3550308", "3", "47300005000101", "1", "1"},
      {"3550308", "1", "1234567890", "1", "1"},
      {"3550308", "1", "1234567890A", "1", "1"},
      {"3550308", "2", "4730000500010", "1", "1"},
      {"3550308", "2", "12ß3456789012", "1", "1"},
      {"3550308", "2", "47300005000101", "", "1"},
      {"3550308", "2", "47300005000101", "123456", "1"},
      {"3550308", "2", "47300005000101", "1", ""},
      {"3550308", "2", "47300005000101", "1", "1234567890123456"}
    ]

    for {mun, tp, insc, ser, num} <- cases do
      input = %NfseDps.IdInput{
        municipality_code: mun,
        insc_type: tp,
        insc: insc,
        series: ser,
        number: num
      }

      assert {:error,
              %Error{kind: :invalid_input, function: "nfseDps.buildId", rule: "nfseDps.R3"}} =
               NfseDps.build_id(input)
    end

    assert {:error, %Error{kind: :invalid_argument, function: "nfseDps.buildId", rule: "C-OPT-1"}} =
             NfseDps.build_id("bad")

    assert_raise Error, fn ->
      NfseDps.build_id!(%NfseDps.IdInput{
        municipality_code: "355030",
        insc_type: "2",
        insc: "47300005000101",
        series: "1",
        number: "1"
      })
    end
  end

  test "registry: nfseDps entries call their domain" do
    assert {:ok, {is_valid_id, 1, []}} = Registry.fetch("nfseDps.isValidId")
    assert is_valid_id.([@cnpj_id], []) == true
    assert is_valid_id.(["bad"], []) == false

    assert {:ok, {parse_id, 1, []}} = Registry.fetch("nfseDps.parseId")
    assert parse_id.([@cnpj_id], []) == NfseDps.parse_id(@cnpj_id)

    assert {:ok, {build_id, 1, []}} = Registry.fetch("nfseDps.buildId")

    assert build_id.(
             [
               %{
                 "municipalityCode" => "3550308",
                 "inscType" => "2",
                 "insc" => "47300005000101",
                 "series" => "1",
                 "number" => "1"
               }
             ],
             []
           ) == {:ok, @cnpj_id}

    assert Registry.fetch("nfseDps.nope") == :error
  end
end
