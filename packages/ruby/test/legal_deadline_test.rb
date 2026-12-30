# frozen_string_literal: true

require "test_helper"

class LegalDeadlineTest < Minitest::Test
  LD = BrasilInterface::LegalDeadline
  CIVIL = "legalDeadline.getCivilDueDate"
  CRIMINAL = "legalDeadline.getCriminalDueDate"
  URGENT = "legalDeadline.getUrgentCriminalDueDate"
  ADMINISTRATIVE = "legalDeadline.getAdministrativeDueDate"
  ALL = {
    CIVIL => LD.method(:get_civil_due_date),
    CRIMINAL => LD.method(:get_criminal_due_date),
    URGENT => LD.method(:get_urgent_criminal_due_date),
    ADMINISTRATIVE => LD.method(:get_administrative_due_date)
  }.freeze

  def test_counts_court_business_days_in_a_civil_deadline
    assert_equal "2026-03-23", LD.get_civil_due_date("2026-03-02", 15, [])
    assert_equal "2026-03-24", LD.get_civil_due_date("2026-03-02", 15, ["2026-03-19", "2026-03-19"].freeze)
    assert_equal "2026-07-10", LD.get_civil_due_date("2026-07-08", 1, [], uf: "SP")
  end

  def test_suspends_the_civil_count_from_20_december_to_20_january
    assert_equal "2026-01-27", LD.get_civil_due_date("2025-12-19", 5, [])
  end

  def test_suspends_the_criminal_count_from_20_december_to_20_january
    assert_equal "2026-01-23", LD.get_criminal_due_date("2025-12-17", 5, [])
  end

  def test_the_urgent_criminal_count_has_no_year_end_recess
    assert_equal "2025-12-22", LD.get_urgent_criminal_due_date("2025-12-17", 5, [])
  end

  def test_refuses_the_removed_year_end_recess_option
    line = '{"fn":"legalDeadline.getCriminalDueDate","args":["2025-12-17",5,[]],"options":{"yearEndRecess":false}}'
    error = BrasilInterface::Eval.respond(line).fetch(:error)

    assert_equal ["invalid_argument", "C-OPT-1", "yearEndRecess"], error.values_at(:kind, :rule, :field)
  end

  def test_adds_the_holidays_of_the_federal_courts
    # Carnival Monday, Holy Week, 11 August, 1 and 2 November, 20 December to 6 January.
    [
      ["2026-02-13", "2026-02-16", "2026-02-18"],
      ["2026-03-31", "2026-04-01", "2026-04-06"],
      ["2026-08-10", "2026-08-11", "2026-08-12"],
      ["2027-10-29", "2027-11-01", "2027-11-03"],
      ["2026-12-18", "2026-12-21", "2027-01-07"]
    ].each do |date, plain, court|
      assert_equal plain, LD.get_urgent_criminal_due_date(date, 1, [])
      assert_equal court, LD.get_urgent_criminal_due_date(date, 1, [], federal_court: true)
    end
  end

  def test_moves_a_criminal_or_administrative_due_day_that_is_not_a_business_day
    assert_equal "2026-03-09", LD.get_criminal_due_date("2026-03-05", 3, [])
    assert_equal "2026-04-22", LD.get_administrative_due_date("2026-04-11", 10, [])
    assert_equal "2026-03-13", LD.get_administrative_due_date("2026-03-02", 10, ["2026-03-12"])
  end

  def test_refuses_a_flag_that_is_not_true_or_false
    assert_error(:invalid_argument, CIVIL, "C-OPT-2", field: "federalCourt") do
      LD.get_civil_due_date("2026-03-02", 1, [], federal_court: "yes")
    end
  end

  def test_checks_the_uf_and_its_holidays_first
    ALL.each do |fn, call|
      assert_error(:invalid_argument, fn, "C-NORM-9") { call.call("x", 0, nil, uf: "XX") }
      assert_error(:unsupported, fn, "legalDeadline.R9") { call.call("x", 1, [], uf: "ES") }
    end
  end

  def test_checks_days_then_closed_days_then_date
    ALL.each do |fn, call|
      [0, 1.5, "3", true].each do |days|
        assert_error(:invalid_argument, fn, "legalDeadline.R2", field: "days") { call.call("x", days, nil) }
      end

      # A hole in a list is no date.
      [nil, "2026-03-02", ["2026-02-30"], [1], [nil]].each do |closed|
        assert_error(:invalid_argument, fn, "legalDeadline.R3", field: "closedDays") { call.call("x", 1, closed) }
      end

      assert_error(:invalid_input, fn, "legalDeadline.R1") { call.call("2026-02-30", 1, []) }
    end
  end

  def test_refuses_a_due_day_after_9999_12_31_at_once_for_a_huge_count
    ALL.each do |fn, call|
      [1, 10**300].each do |days|
        assert_error(:out_of_range, fn, "legalDeadline.R14") { call.call("9999-12-31", days, []) }
      end
    end

    assert_equal "9999-12-31", LD.get_administrative_due_date("9999-12-30", 1, [])
  end
end
