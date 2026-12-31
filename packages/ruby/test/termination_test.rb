# frozen_string_literal: true

require "test_helper"

class TerminationTest < Minitest::Test
  TERM = BrasilInterface::Termination
  INPUT = BrasilInterface::Termination::TerminationInput
  BASE = {
    gross_salary: "3000.00",
    admission_date: "2024-01-15",
    termination_date: "2026-06-15",
    termination_type: "dismissal_without_cause",
    notice_mode: "indemnified"
  }.freeze

  def test_calculates_dismissal_without_cause_with_optional_fields
    result = TERM.calculate(INPUT.new(**BASE, expired_vacation_periods: 1, fgts_balance: "7200.00"))

    assert_equal({
      salary_balance: "1500.00",
      notice_days: 36,
      notice_pay: "3600.00",
      thirteenth_proportional: "1750.00",
      proportional_vacation: "1500.00",
      proportional_vacation_third: "500.00",
      expired_vacation: "3000.00",
      expired_vacation_third: "1000.00",
      total_gross: "12850.00",
      fgts_fine: "2880.00"
    }, result.to_h)
  end

  def test_calculates_mutual_agreement_and_resignation
    mutual = TERM.calculate(INPUT.new(**BASE, termination_type: "mutual_agreement", fgts_balance: "7200.00"))

    assert_equal ["1800.00", "1440.00", "7050.00"], [mutual.notice_pay, mutual.fgts_fine, mutual.total_gross]

    resign_indemnified = TERM.calculate(INPUT.new(**BASE, termination_type: "resignation", notice_mode: "indemnified"))

    assert_equal [30, "0.00", "0.00"], [resign_indemnified.notice_days, resign_indemnified.notice_pay, resign_indemnified.fgts_fine]
  end

  def test_calculates_worked_notice_and_for_cause
    worked = TERM.calculate(INPUT.new(**BASE, notice_mode: "worked"))

    assert_equal [36, "0.00", "1500.00", "1250.00", "416.67"],
      [worked.notice_days, worked.notice_pay, worked.thirteenth_proportional, worked.proportional_vacation, worked.proportional_vacation_third]

    cause = TERM.calculate(INPUT.new(**BASE, termination_type: "dismissal_for_cause", notice_mode: "waived", fgts_balance: "7200.00"))

    assert_equal [0, "0.00", "0.00", "0.00", "1500.00", "0.00"],
      [cause.notice_days, cause.notice_pay, cause.thirteenth_proportional, cause.proportional_vacation, cause.total_gross, cause.fgts_fine]
  end

  def test_notice_days_cap_and_same_year
    capped = TERM.calculate(INPUT.new(**BASE, admission_date: "2000-01-01", termination_date: "2026-01-31", notice_mode: "worked"))

    assert_equal [90, "3000.00"], [capped.notice_days, capped.salary_balance]

    same_year = TERM.calculate(INPUT.new(**BASE, admission_date: "2026-03-10", termination_date: "2026-05-05", notice_mode: "worked"))

    assert_equal [30, "500.00", "500.00", "500.00"],
      [same_year.notice_days, same_year.salary_balance, same_year.thirteenth_proportional, same_year.proportional_vacation]

    short_same_month = TERM.calculate(INPUT.new(**BASE, admission_date: "2026-03-10", termination_date: "2026-03-15", notice_mode: "worked"))

    assert_equal ["600.00", "0.00", "0.00"], [short_same_month.salary_balance, short_same_month.thirteenth_proportional, short_same_month.proportional_vacation]
  end

  def test_leap_year_and_before_anniversary
    leap = TERM.calculate(INPUT.new(**BASE, admission_date: "2024-02-29", termination_date: "2025-02-28", notice_mode: "worked"))

    assert_equal [30, "3000.00", "3000.00"], [leap.notice_days, leap.salary_balance, leap.proportional_vacation]

    before_anniv = TERM.calculate(INPUT.new(**BASE, admission_date: "2024-06-20", termination_date: "2026-06-15", notice_mode: "worked"))

    assert_equal [33, "3000.00"], [before_anniv.notice_days, before_anniv.proportional_vacation]
  end

  def test_vacation_inclusive_fraction_and_full_month
    inclusive = TERM.calculate(INPUT.new(**BASE, admission_date: "2025-05-01", termination_date: "2026-05-15", notice_mode: "worked"))

    assert_equal "250.00", inclusive.proportional_vacation

    full_month = TERM.calculate(INPUT.new(**BASE, admission_date: "2026-01-01", termination_date: "2026-01-31", notice_mode: "worked"))

    assert_equal "3000.00", full_month.salary_balance
  end

  def test_february_full_and_mid_month
    feb_full = TERM.calculate(INPUT.new(**BASE, admission_date: "2026-02-01", termination_date: "2026-02-28", notice_mode: "worked"))

    assert_equal "3000.00", feb_full.salary_balance

    feb_leap = TERM.calculate(INPUT.new(**BASE, admission_date: "2024-01-01", termination_date: "2024-02-29", notice_mode: "worked"))

    assert_equal "3000.00", feb_leap.salary_balance

    feb_mid = TERM.calculate(INPUT.new(**BASE, admission_date: "2026-02-10", termination_date: "2026-02-28", notice_mode: "worked"))

    assert_equal "1900.00", feb_mid.salary_balance
  end

  def test_notice_projection_crossing_year_and_anniversary
    cross_year = TERM.calculate(INPUT.new(**BASE, admission_date: "2025-01-01", termination_date: "2025-12-20", notice_mode: "indemnified"))

    assert_equal [30, "3250.00"], [cross_year.notice_days, cross_year.thirteenth_proportional]

    cross_anniv = TERM.calculate(INPUT.new(**BASE, admission_date: "2024-06-20", termination_date: "2026-06-15", notice_mode: "indemnified"))

    assert_equal [33, "3250.00"], [cross_anniv.notice_days, cross_anniv.proportional_vacation]
  end

  def test_decimal_parsing_handles_single_and_zero_fractional_digits
    whole = TERM.calculate(INPUT.new(**BASE, gross_salary: "3000", fgts_balance: "100.5", notice_mode: "worked"))

    assert_equal ["1500.00", "40.20"], [whole.salary_balance, whole.fgts_fine]
  end

  def test_rejects_invalid_salary_and_fields
    assert_error(:invalid_argument, "termination.calculate", "termination.R1", field: "fields") { TERM.calculate(nil) }
    assert_error(:invalid_argument, "termination.calculate", "termination.R1", field: "grossSalary") { TERM.calculate(INPUT.new(**BASE, gross_salary: "-10.00")) }
    assert_error(:invalid_argument, "termination.calculate", "termination.R1", field: "grossSalary") { TERM.calculate(INPUT.new(**BASE, gross_salary: 3000)) }
  end

  def test_rejects_invalid_dates
    assert_error(:invalid_argument, "termination.calculate", "termination.R1", field: "admissionDate") { TERM.calculate(INPUT.new(**BASE, admission_date: "2024-02-30")) }
    assert_error(:invalid_argument, "termination.calculate", "termination.R1", field: "terminationDate") { TERM.calculate(INPUT.new(**BASE, termination_date: "2023-01-01")) }
    assert_error(:invalid_argument, "termination.calculate", "termination.R1", field: "terminationDate") { TERM.calculate(INPUT.new(**BASE, termination_date: "bad")) }
  end

  def test_rejects_invalid_type_and_notice
    assert_error(:invalid_argument, "termination.calculate", "termination.R2", field: "terminationType") { TERM.calculate(INPUT.new(**BASE, termination_type: "other")) }
    assert_error(:invalid_argument, "termination.calculate", "termination.R2", field: "terminationType") { TERM.calculate(INPUT.new(**BASE, termination_type: 1)) }
    assert_error(:invalid_argument, "termination.calculate", "termination.R2", field: "noticeMode") { TERM.calculate(INPUT.new(**BASE, notice_mode: "other")) }
  end

  def test_rejects_invalid_optional_fields
    assert_error(:invalid_argument, "termination.calculate", "termination.R1", field: "expiredVacationPeriods") { TERM.calculate(INPUT.new(**BASE, expired_vacation_periods: -1)) }
    assert_error(:invalid_argument, "termination.calculate", "termination.R1", field: "expiredVacationPeriods") { TERM.calculate(INPUT.new(**BASE, expired_vacation_periods: "1")) }
    assert_error(:invalid_argument, "termination.calculate", "termination.R1", field: "fgtsBalance") { TERM.calculate(INPUT.new(**BASE, fgts_balance: "1.234")) }
  end

  def test_registry_handles_camel_case_and_unknown_field
    calc = BrasilInterface::REGISTRY.fetch("termination.calculate").first
    raw = {
      "grossSalary" => "3000.00",
      "admissionDate" => "2024-01-15",
      "terminationDate" => "2026-06-15",
      "terminationType" => "resignation",
      "noticeMode" => "worked"
    }

    assert_equal "4666.67", calc.call([raw], {}).total_gross
    assert_error(:invalid_argument, "termination.calculate", "C-OPT-1", field: "extra") { calc.call([raw.merge("extra" => 1)], {}) }
  end
end
