defmodule BrasilInterface.NfeCheckTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.NfeCheck
  alias BrasilInterface.NfeCheck.Input
  alias BrasilInterface.NfeCheck.ItemInput
  alias BrasilInterface.Registry

  @valid_key "35260747300005000101550010000000011000000013"
  @valid_cnpj "47.300.005/0001-01"
  @other_cnpj "11.222.333/0001-81"
  @valid_cpf "52998224725"

  defp input(overrides) do
    struct!(
      Input,
      Keyword.merge(
        [
          access_key: @valid_key,
          issuer_cnpj: @valid_cnpj,
          recipient_document: "",
          products_total_cents: 10_000,
          discount_cents: 0,
          icms_deson_cents: 0,
          additions_cents: 0,
          invoice_total_cents: 10_000
        ],
        overrides
      )
    )
  end

  defp item(overrides \\ []) do
    struct!(
      ItemInput,
      Keyword.merge(
        [
          ncm_code: "01012100",
          cfop_code: "5102",
          tax_situation: "000",
          quantity: "2",
          unit_price: "10.00",
          item_total_cents: 2_000
        ],
        overrides
      )
    )
  end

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
    assert NfeCheck.check(input(discount_cents: 500, additions_cents: 500)) == []
    assert NfeCheck.check(input(recipient_document: "   ")) == []
    assert NfeCheck.check(input(recipient_document: @valid_cpf)) == []
    assert NfeCheck.check(input(recipient_document: @other_cnpj)) == []
  end

  test "check returns issues in fixed order" do
    assert NfeCheck.check(
             input(
               access_key: "35260747300005000101550010000000011000000014",
               issuer_cnpj: "47300005000102",
               recipient_document: "123",
               invoice_total_cents: 9_999
             )
           ) == [
             "invalid_access_key",
             "invalid_issuer_cnpj",
             "invalid_recipient_document",
             "total_mismatch"
           ]

    assert NfeCheck.check(input(issuer_cnpj: @other_cnpj)) == ["issuer_key_mismatch"]

    assert NfeCheck.check(
             input(
               issuer_cnpj: "47300005000101",
               products_total_cents: -100,
               invoice_total_cents: -100
             )
           ) == ["negative_amount"]

    assert NfeCheck.check(
             input(
               issuer_cnpj: "47300005000101",
               products_total_cents: 100,
               invoice_total_cents: -1
             )
           ) == ["negative_amount"]
  end

  test "check_item returns an empty list for valid fields" do
    assert NfeCheck.check_item(item(quantity: "2.5", item_total_cents: 2_500)) == []

    assert NfeCheck.check_item(
             item(
               tax_situation: "101",
               quantity: "3",
               unit_price: "0.3333",
               item_total_cents: 100
             )
           ) == []

    assert NfeCheck.check_item(item(tax_situation: "102", quantity: "0", item_total_cents: 0)) ==
             []

    assert NfeCheck.check_item(item(item_total_cents: 2_001)) == []
    assert NfeCheck.check_item(item(item_total_cents: 1_999)) == []
    assert NfeCheck.check_item(item(quantity: " \u00A02.5\t", item_total_cents: 2_500)) == []
    # HALF_EVEN tie checks: 0.5 -> 0, 1.5 -> 2, 2.5 -> 2, 0.50000001 -> 1.
    assert NfeCheck.check_item(item(quantity: "1", unit_price: "0.005", item_total_cents: 0)) ==
             []

    assert NfeCheck.check_item(item(quantity: "1", unit_price: "0.015", item_total_cents: 2)) ==
             []

    assert NfeCheck.check_item(item(quantity: "1", unit_price: "0.025", item_total_cents: 2)) ==
             []

    assert NfeCheck.check_item(
             item(quantity: "1", unit_price: "0.0050000001", item_total_cents: 1)
           ) == []
  end

  test "check_item returns issues in fixed order" do
    assert NfeCheck.check_item(
             item(
               ncm_code: "00000000",
               cfop_code: "9999",
               tax_situation: "99",
               item_total_cents: 2_500
             )
           ) == [
             "invalid_ncm",
             "invalid_cfop",
             "invalid_tax_situation",
             "item_total_mismatch"
           ]

    assert NfeCheck.check_item(item(item_total_cents: 2_002)) == ["item_total_mismatch"]
    assert NfeCheck.check_item(item(item_total_cents: 1_998)) == ["item_total_mismatch"]

    assert NfeCheck.check_item(item(quantity: "-1", item_total_cents: 1_000)) == [
             "negative_amount"
           ]

    assert NfeCheck.check_item(item(unit_price: "-10.00", item_total_cents: 2_000)) == [
             "negative_amount"
           ]

    assert NfeCheck.check_item(item(item_total_cents: -1)) == ["negative_amount"]

    assert NfeCheck.check_item(
             item(quantity: "123456789012", unit_price: "1", item_total_cents: 0)
           ) ==
             ["negative_amount"]

    assert NfeCheck.check_item(item(quantity: "1.12345", unit_price: "1", item_total_cents: 0)) ==
             ["negative_amount"]

    assert NfeCheck.check_item(
             item(quantity: "1", unit_price: "1.12345678901", item_total_cents: 0)
           ) ==
             ["negative_amount"]

    assert NfeCheck.check_item(item(quantity: "1,5", item_total_cents: 1_500)) == [
             "negative_amount"
           ]

    assert NfeCheck.check_item(item(quantity: <<0xFF>>, item_total_cents: 0)) == [
             "negative_amount"
           ]

    assert NfeCheck.check_item(item(quantity: "1", item_total_cents: 1.5)) == ["negative_amount"]

    assert NfeCheck.check_item(
             item(
               quantity: "99999999999.9999",
               unit_price: "99999999999.9999999999",
               item_total_cents: 1_000_000
             )
           ) == ["item_total_mismatch"]
  end

  test "registry: nfeCheck.expectedTotal, nfeCheck.check, and nfeCheck.checkItem call their domain" do
    assert {:ok, {expected_total, 4, []}} = Registry.fetch("nfeCheck.expectedTotal")

    assert expected_total.([10_000, 500, 200, 1_700], []) ==
             NfeCheck.expected_total(10_000, 500, 200, 1_700)

    assert {:ok, {check, 1, []}} = Registry.fetch("nfeCheck.check")

    args = [
      %{
        "accessKey" => @valid_key,
        "issuerCnpj" => @valid_cnpj,
        "recipientDocument" => "",
        "productsTotalCents" => 10_000,
        "discountCents" => 500,
        "icmsDesonCents" => 0,
        "additionsCents" => 500,
        "invoiceTotalCents" => 10_000
      }
    ]

    assert check.(args, []) == NfeCheck.check(input(discount_cents: 500, additions_cents: 500))

    assert {:ok, {check_item, 1, []}} = Registry.fetch("nfeCheck.checkItem")

    item_args = [
      %{
        "ncmCode" => "01012100",
        "cfopCode" => "5102",
        "taxSituation" => "000",
        "quantity" => "2",
        "unitPrice" => "10.00",
        "itemTotalCents" => 2_000
      }
    ]

    assert check_item.(item_args, []) == NfeCheck.check_item(item())
    assert Registry.fetch("nfeCheck.nope") == :error
  end
end
