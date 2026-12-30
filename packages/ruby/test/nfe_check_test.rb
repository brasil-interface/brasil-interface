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
    assert_error(:invalid_input, "nfeCheck.expectedTotal", "nfeCheck.R1") { CHECK.expected_total(-1, 0, 0, 0) }
    assert_error(:invalid_input, "nfeCheck.expectedTotal", "nfeCheck.R1") { CHECK.expected_total(0, -1, 0, 0) }
    assert_error(:invalid_input, "nfeCheck.expectedTotal", "nfeCheck.R1") { CHECK.expected_total(0, 0, -1, 0) }
    assert_error(:invalid_input, "nfeCheck.expectedTotal", "nfeCheck.R1") { CHECK.expected_total(0, 0, 0, -1) }
    assert_error(:invalid_input, "nfeCheck.expectedTotal", "nfeCheck.R1") { CHECK.expected_total(1.5, 0, 0, 0) }
    assert_error(:invalid_input, "nfeCheck.expectedTotal", "nfeCheck.R1") { CHECK.expected_total(nil, 0, 0, 0) }
  end

  def test_check_returns_empty_for_valid_fields
    assert_equal [], CHECK.check(VALID_KEY, VALID_ISSUER, "", 10_000, 500, 0, 500, 10_000)
    assert_equal [], CHECK.check(VALID_KEY, VALID_ISSUER, "   ", 10_000, 0, 0, 0, 10_000)
    assert_equal [], CHECK.check(VALID_KEY, VALID_ISSUER, nil, 10_000, 0, 0, 0, 10_000)
    assert_equal [], CHECK.check(VALID_KEY, VALID_ISSUER, VALID_CPF, 10_000, 0, 0, 0, 10_000)
    assert_equal [], CHECK.check(VALID_KEY, VALID_ISSUER, OTHER_ISSUER, 10_000, 0, 0, 0, 10_000)
  end

  def test_check_reports_issues_in_fixed_order
    assert_equal(
      %w[invalid_access_key invalid_issuer_cnpj invalid_recipient_document total_mismatch],
      CHECK.check("35260747300005000101550010000000011000000014", "47300005000102", "123", 10_000, 0, 0, 0, 9_999)
    )
  end

  def test_check_reports_issuer_key_mismatch_only_when_both_valid
    assert_equal ["issuer_key_mismatch"], CHECK.check(VALID_KEY, OTHER_ISSUER, "", 10_000, 0, 0, 0, 10_000)
    assert_equal ["invalid_access_key"], CHECK.check("bad", OTHER_ISSUER, "", 10_000, 0, 0, 0, 10_000)
    assert_equal ["invalid_issuer_cnpj"], CHECK.check(VALID_KEY, "bad", "", 10_000, 0, 0, 0, 10_000)
  end

  def test_check_reports_negative_amount_without_total_mismatch
    assert_equal ["negative_amount"], CHECK.check(VALID_KEY, VALID_ISSUER, "", -100, 0, 0, 0, -100)
    assert_equal ["negative_amount"], CHECK.check(VALID_KEY, VALID_ISSUER, "", 100, 0, 0, 0, -1)
    assert_equal ["negative_amount"], CHECK.check(VALID_KEY, VALID_ISSUER, "", 100, 1.5, 0, 0, 100)
  end

  def test_check_item_returns_empty_for_valid_cst_and_csosn
    assert_equal [], CHECK.check_item("01012100", "5102", "000", 2, 1_000, 2_000)
    assert_equal [], CHECK.check_item("01012100", "5102", "101", 2, 1_000, 2_000)
  end

  def test_check_item_reports_issues_in_fixed_order
    assert_equal(
      %w[invalid_ncm invalid_cfop invalid_tax_situation item_total_mismatch],
      CHECK.check_item("00000000", "9999", "99", 2, 1_000, 2_500)
    )
  end

  def test_check_item_reports_negative_amount_without_total_mismatch
    assert_equal ["negative_amount"], CHECK.check_item("01012100", "5102", "000", -1, 1_000, -1_000)
    assert_equal ["negative_amount"], CHECK.check_item("01012100", "5102", "000", 2, -1, 2_000)
    assert_equal ["negative_amount"], CHECK.check_item("01012100", "5102", "000", 2, 1_000, -1)
    assert_equal ["negative_amount"], CHECK.check_item("01012100", "5102", "000", 1.5, 1_000, 1_500)
  end
end
