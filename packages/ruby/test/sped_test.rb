# frozen_string_literal: true

require "test_helper"

class SpedTest < Minitest::Test
  S = BrasilInterface::Sped

  VALID = [
    "|0000|018|0|01062026|30062026|EMPRESA EXEMPLO|",
    "|9900|0000|1|",
    "|9900|9900|4|",
    "|9900|9990|1|",
    "|9900|9999|1|",
    "|9990|6|",
    "|9999|7|"
  ].join("\n") + "\n"

  def test_accepts_valid_sped_file_with_lf_and_crlf
    expected = S::SpedCheckResult.new(valid: true, line_count: 7, issues: [])

    assert_equal expected, S.check_structure(VALID)
    assert_equal expected, S.check_structure(VALID.gsub("\n", "\r\n").chomp("\r\n"))
  end

  def test_reports_framing_and_register_errors_and_missing_envelope
    result = S.check_structure("bad\n|\n|ab|\n||\n")

    assert_equal [false, 4], [result.valid, result.line_count]
    assert_equal %w[bad_framing bad_framing bad_register bad_register missing_opening missing_closing],
      result.issues.map(&:code)
    assert_equal ["", "", "ab", "", "", ""], result.issues.map(&:register)
  end

  def test_reports_missing_opening_and_closing_when_other_registers_present
    result = S.check_structure("|0001|0|\n|9990|1|\n")

    refute result.valid
    assert_equal [
      S::SpedIssue.new(line: 1, register: "0001", code: "missing_opening", message: "first line must be register 0000"),
      S::SpedIssue.new(line: 2, register: "9990", code: "missing_closing", message: "last line must be register 9999")
    ], result.issues
  end

  def test_reports_register_block_and_line_count_mismatches
    content = "|0000|018|0|01062026|30062026|EMPRESA|\n|0990|9|\n|9900|0000|x|\n|9990|9|\n|9999|1|\n"
    result = S.check_structure(content)

    assert_equal [false, 5], [result.valid, result.line_count]
    assert_equal [
      S::SpedIssue.new(line: 2, register: "0990", code: "block_count_mismatch", message: "block 0 count mismatch: declared 9, actual 2"),
      S::SpedIssue.new(line: 3, register: "9900", code: "register_count_mismatch", message: "register 0000 count mismatch: declared x, actual 1"),
      S::SpedIssue.new(line: 4, register: "9990", code: "block9_count_mismatch", message: "block 9 count mismatch: declared 9, actual 3"),
      S::SpedIssue.new(line: 5, register: "9999", code: "line_count_mismatch", message: "line count mismatch: declared 1, actual 5"),
      S::SpedIssue.new(line: 0, register: "0990", code: "missing_register_count", message: "missing 9900 count for register 0990"),
      S::SpedIssue.new(line: 0, register: "9900", code: "missing_register_count", message: "missing 9900 count for register 9900"),
      S::SpedIssue.new(line: 0, register: "9990", code: "missing_register_count", message: "missing 9900 count for register 9990"),
      S::SpedIssue.new(line: 0, register: "9999", code: "missing_register_count", message: "missing 9900 count for register 9999")
    ], result.issues
  end

  def test_reports_duplicate_and_missing_9900_register_counts
    content = "|0000|018|0|01062026|30062026|EMPRESA|\n|9900|0000|1|\n|9900|0000|1|\n|9900|9900|3|\n|9999|5|\n"
    result = S.check_structure(content)

    assert_equal [false, 5], [result.valid, result.line_count]
    assert_equal [
      S::SpedIssue.new(line: 3, register: "9900", code: "duplicate_register_count", message: "duplicate 9900 count for register 0000"),
      S::SpedIssue.new(line: 0, register: "9999", code: "missing_register_count", message: "missing 9900 count for register 9999")
    ], result.issues
  end

  def test_reports_reversed_and_invalid_opening_dates
    reversed = S.check_structure("|0000|018|0|30062026|01062026|EMPRESA|\n|9999|2|\n")
    bad_cal = S.check_structure("|0000|018|0|31022026|01032026|EMPRESA|\n|9999|2|\n")
    zero_year = S.check_structure("|0000|018|0|01010000|02010000|EMPRESA|\n|9999|2|\n")

    assert_equal [S::SpedIssue.new(line: 1, register: "0000", code: "invalid_date_range", message: "DT_INI is after DT_FIN")], reversed.issues
    assert_equal [S::SpedIssue.new(line: 1, register: "0000", code: "invalid_date_range", message: "invalid DT_INI or DT_FIN date")], bad_cal.issues
    assert_equal [S::SpedIssue.new(line: 1, register: "0000", code: "invalid_date_range", message: "invalid DT_INI or DT_FIN date")], zero_year.issues
  end

  def test_ignores_non_8_digit_opening_dates
    short_dates = S.check_structure("|0000|018|0||30062026|EMPRESA|\n|9999|2|\n")

    assert short_dates.valid
  end

  def test_refuses_empty_whitespace_and_non_text_input_with_sped_r1
    ["", "   \n\t ", nil, 123, "\xFFa"].each do |value|
      assert_error(:invalid_input, "sped.checkStructure", "sped.R1") { S.check_structure(value) }
    end
  end
end
