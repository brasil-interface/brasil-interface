# frozen_string_literal: true

require "test_helper"

class NfeCheckTest < Minitest::Test
  CHECK = BrasilInterface::NfeCheck
  VALID_KEY = "35260747300005000101550010000000011000000013"
  VALID_ISSUER = "47.300.005/0001-01"
  OTHER_ISSUER = "11.222.333/0001-81"
  VALID_CPF = "52998224725"

  def test_expected_total_computes_vnf
    assert_equal 11_000, CHECK.expected_total(10_000, 500, 200, 1_700)
    assert_equal 0, CHECK.expected_total(0, 0, 0, 0)
  end

  def test_expected_total_rejects_negative_or_non_integer_amounts
    [[-1, 0, 0, 0], [0, -1, 0, 0], [0, 0, -1, 0], [0, 0, 0, -1], [1.5, 0, 0, 0], [nil, 0, 0, 0]].each do |args|
      assert_error(:invalid_input, "nfeCheck.expectedTotal", "nfeCheck.R1") { CHECK.expected_total(*args) }
    end
  end

  def input(**overrides)
    CHECK::NfeCheckInput.new(
      access_key: VALID_KEY,
      issuer_cnpj: VALID_ISSUER,
      recipient_document: "",
      products_total_cents: 10_000,
      discount_cents: 0,
      icms_deson_cents: 0,
      additions_cents: 0,
      invoice_total_cents: 10_000,
      **overrides
    )
  end

  def item_input(**overrides)
    CHECK::NfeCheckItemInput.new(
      ncm_code: "01012100",
      cfop_code: "5102",
      tax_situation: "000",
      quantity: "2",
      unit_price: "10.00",
      item_total_cents: 2_000,
      **overrides
    )
  end

  def test_check_returns_empty_for_valid_fields
    [
      {discount_cents: 500, additions_cents: 500},
      {recipient_document: "   "},
      {recipient_document: nil},
      {recipient_document: VALID_CPF},
      {recipient_document: OTHER_ISSUER}
    ].each do |overrides|
      assert_empty CHECK.check(input(**overrides))
    end
  end

  def test_check_reports_issues_in_fixed_order
    assert_equal(
      %w[invalid_access_key invalid_issuer_cnpj invalid_recipient_document total_mismatch],
      CHECK.check(
        input(
          access_key: "35260747300005000101550010000000011000000014",
          issuer_cnpj: "47300005000102",
          recipient_document: "123",
          invoice_total_cents: 9_999
        )
      )
    )
  end

  def test_check_reports_issuer_key_mismatch_only_when_both_valid
    assert_equal ["issuer_key_mismatch"], CHECK.check(input(issuer_cnpj: OTHER_ISSUER))
    assert_equal ["invalid_access_key"], CHECK.check(input(access_key: "bad", issuer_cnpj: OTHER_ISSUER))
    assert_equal ["invalid_issuer_cnpj"], CHECK.check(input(issuer_cnpj: "bad"))
  end

  def test_check_reports_negative_amount_without_total_mismatch
    assert_equal ["negative_amount"], CHECK.check(input(products_total_cents: -100, invoice_total_cents: -100))
    assert_equal ["negative_amount"], CHECK.check(input(products_total_cents: 100, invoice_total_cents: -1))
    assert_equal ["negative_amount"], CHECK.check(input(products_total_cents: 100, discount_cents: 1.5, invoice_total_cents: 100))
  end

  def test_check_item_returns_empty_for_valid_cst_and_csosn
    [
      {quantity: "2.5", item_total_cents: 2_500},
      {tax_situation: "101", quantity: "3", unit_price: "0.3333", item_total_cents: 100},
      {quantity: " 2 ", unit_price: " 10.00 "},
      {item_total_cents: 2_001},
      {item_total_cents: 1_999}
    ].each do |overrides|
      assert_empty CHECK.check_item(item_input(**overrides))
    end
  end

  def test_check_item_reports_issues_in_fixed_order
    assert_equal(
      %w[invalid_ncm invalid_cfop invalid_tax_situation item_total_mismatch],
      CHECK.check_item(item_input(ncm_code: "00000000", cfop_code: "9999", tax_situation: "99", item_total_cents: 2_500))
    )
    assert_equal ["item_total_mismatch"], CHECK.check_item(item_input(item_total_cents: 2_002))
  end

  def test_check_item_rounds_half_even_without_overflow
    [
      [[], {quantity: "1", unit_price: "0.025", item_total_cents: 2}],
      [["item_total_mismatch"], {quantity: "1", unit_price: "0.025", item_total_cents: 4}],
      [[], {quantity: "1", unit_price: "0.035", item_total_cents: 4}],
      [["item_total_mismatch"], {quantity: "1", unit_price: "0.035", item_total_cents: 2}],
      [["item_total_mismatch"], {quantity: "99999999999", unit_price: "99999999999", item_total_cents: 0}]
    ].each do |expected, overrides|
      assert_equal expected, CHECK.check_item(item_input(**overrides))
    end
  end

  def test_check_item_reports_negative_amount_without_total_mismatch
    [
      {quantity: "-1", item_total_cents: 0},
      {unit_price: "-1.00", item_total_cents: 0},
      {item_total_cents: -1},
      {quantity: "1.12345", item_total_cents: 0},
      {quantity: "1", unit_price: "1.12345678901", item_total_cents: 0},
      {quantity: "100000000000", unit_price: "1", item_total_cents: 0},
      {quantity: "1,5", item_total_cents: 0},
      {quantity: nil, item_total_cents: 0},
      {quantity: 2},
      {item_total_cents: 20.0}
    ].each do |overrides|
      assert_equal ["invalid_amount"], CHECK.check_item(item_input(**overrides))
    end
  end

  def test_a_missing_record_is_a_bad_argument
    assert_error(:invalid_argument, "nfeCheck.check", "nfeCheck.R3") { CHECK.check(nil) }
    assert_error(:invalid_argument, "nfeCheck.checkItem", "nfeCheck.R4") { CHECK.check_item(nil) }
  end
end
