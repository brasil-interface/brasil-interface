defmodule BrasilInterface.NfeCheckTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.NfeCheck
  alias BrasilInterface.Registry

  @valid_key "35260747300005000101550010000000011000000013"
  @valid_cnpj "47.300.005/0001-01"
  @other_cnpj "11.222.333/0001-81"
  @valid_cpf "52998224725"

  test "expected_total computes W16-10 formula in cents" do
    assert NfeCheck.expected_total(10_000, 500, 200, 1_700) == {:ok, 11_000}
    assert NfeCheck.expected_total!(0, 0, 0, 0) == 0
  end

  test "expected_total rejects negative and non-integer amounts with invalid_input" do
    for args <- [
          [-1, 0, 0, 0],
          [0, -1, 0, 0],
          [0, 0, -1, 0],
          [0, 0, 0, -1],
          [1.5, 0, 0, 0]
        ] do
      assert {:error,
              %Error{
                kind: :invalid_input,
                function: "nfeCheck.expectedTotal",
                rule: "nfeCheck.R1",
                field: nil
              }} = apply(NfeCheck, :expected_total, args)
    end

    assert_raise Error, fn -> NfeCheck.expected_total!(-1, 0, 0, 0) end
  end

  test "check returns an empty list for valid fields" do
    assert NfeCheck.check(@valid_key, @valid_cnpj, "", 10_000, 500, 0, 500, 10_000) == []
    assert NfeCheck.check(@valid_key, @valid_cnpj, "   ", 10_000, 0, 0, 0, 10_000) == []
    assert NfeCheck.check(@valid_key, @valid_cnpj, @valid_cpf, 10_000, 0, 0, 0, 10_000) == []
    assert NfeCheck.check(@valid_key, @valid_cnpj, @other_cnpj, 10_000, 0, 0, 0, 10_000) == []
  end

  test "check returns issues in fixed order" do
    assert NfeCheck.check(
             "35260747300005000101550010000000011000000014",
             "47300005000102",
             "123",
             10_000,
             0,
             0,
             0,
             9_999
           ) == [
             "invalid_access_key",
             "invalid_issuer_cnpj",
             "invalid_recipient_document",
             "total_mismatch"
           ]

    assert NfeCheck.check(@valid_key, @other_cnpj, "", 10_000, 0, 0, 0, 10_000) == [
             "issuer_key_mismatch"
           ]

    assert NfeCheck.check(@valid_key, "47300005000101", "", -100, 0, 0, 0, -100) == [
             "negative_amount"
           ]

    assert NfeCheck.check(@valid_key, "47300005000101", "", 100, 0, 0, 0, -1) == [
             "negative_amount"
           ]
  end

  test "check_item returns an empty list for valid fields" do
    assert NfeCheck.check_item("01012100", "5102", "000", 2, 1_000, 2_000) == []
    assert NfeCheck.check_item("01012100", "5102", "102", 0, 1_000, 0) == []
  end

  test "check_item returns issues in fixed order" do
    assert NfeCheck.check_item("00000000", "9999", "99", 2, 1_000, 2_500) == [
             "invalid_ncm",
             "invalid_cfop",
             "invalid_tax_situation",
             "item_total_mismatch"
           ]

    assert NfeCheck.check_item("01012100", "5102", "000", -1, 1_000, -1_000) == [
             "negative_amount"
           ]

    assert NfeCheck.check_item("01012100", "5102", "000", 2, -1_000, -2_000) == [
             "negative_amount"
           ]

    assert NfeCheck.check_item("01012100", "5102", "000", 2, 1_000, -1) == [
             "negative_amount"
           ]

    assert NfeCheck.check_item("01012100", "5102", "000", 1.5, 1_000, 1_500) == [
             "negative_amount"
           ]
  end

  test "registry: nfeCheck.expectedTotal, nfeCheck.check, and nfeCheck.checkItem call their domain" do
    assert {:ok, {expected_total, 4, []}} = Registry.fetch("nfeCheck.expectedTotal")

    assert expected_total.([10_000, 500, 200, 1_700], []) ==
             NfeCheck.expected_total(10_000, 500, 200, 1_700)

    assert {:ok, {check, 8, []}} = Registry.fetch("nfeCheck.check")

    args = [@valid_key, @valid_cnpj, "", 10_000, 500, 0, 500, 10_000]
    assert check.(args, []) == NfeCheck.check(@valid_key, @valid_cnpj, "", 10_000, 500, 0, 500, 10_000)

    assert {:ok, {check_item, 6, []}} = Registry.fetch("nfeCheck.checkItem")

    item_args = ["01012100", "5102", "000", 2, 1_000, 2_000]

    assert check_item.(item_args, []) ==
             NfeCheck.check_item("01012100", "5102", "000", 2, 1_000, 2_000)

    assert Registry.fetch("nfeCheck.nope") == :error
  end
end
