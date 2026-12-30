defmodule BrasilInterface.LegalDeadlineTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.LegalDeadline

  @all [
    &LegalDeadline.get_civil_due_date/4,
    &LegalDeadline.get_criminal_due_date/4,
    &LegalDeadline.get_urgent_criminal_due_date/4,
    &LegalDeadline.get_administrative_due_date/4
  ]

  test "counts court business days in a civil deadline" do
    assert LegalDeadline.get_civil_due_date("2026-03-02", 15, []) == {:ok, "2026-03-23"}

    assert LegalDeadline.get_civil_due_date("2026-03-02", 15, ["2026-03-19", "2026-03-19"]) ==
             {:ok, "2026-03-24"}

    assert LegalDeadline.get_civil_due_date("2026-07-08", 1, [], uf: "SP") == {:ok, "2026-07-10"}
  end

  test "suspends the count from 20 December to 20 January, except for an urgent criminal deadline" do
    assert LegalDeadline.get_civil_due_date("2025-12-19", 5, []) == {:ok, "2026-01-27"}
    assert LegalDeadline.get_criminal_due_date("2025-12-17", 5, []) == {:ok, "2026-01-23"}
    assert LegalDeadline.get_urgent_criminal_due_date("2025-12-17", 5, []) == {:ok, "2025-12-22"}
  end

  test "adds the holidays of the federal courts to an urgent criminal deadline" do
    # Carnival Monday, Holy Week, 11 August, 1 and 2 November, 20 December to 6 January.
    for {date, plain, court} <- [
          {"2026-02-13", "2026-02-16", "2026-02-18"},
          {"2026-03-31", "2026-04-01", "2026-04-06"},
          {"2026-08-10", "2026-08-11", "2026-08-12"},
          {"2027-10-29", "2027-11-01", "2027-11-03"},
          {"2026-12-18", "2026-12-21", "2027-01-07"}
        ] do
      assert LegalDeadline.get_urgent_criminal_due_date(date, 1, []) == {:ok, plain}

      assert LegalDeadline.get_urgent_criminal_due_date(date, 1, [], federal_court: true) ==
               {:ok, court}
    end
  end

  test "moves a criminal or administrative due day that is not a business day" do
    assert LegalDeadline.get_criminal_due_date("2026-03-05", 3, []) == {:ok, "2026-03-09"}
    assert LegalDeadline.get_administrative_due_date("2026-04-11", 10, []) == {:ok, "2026-04-22"}

    assert LegalDeadline.get_administrative_due_date("2026-03-02", 10, ["2026-03-12"]) ==
             {:ok, "2026-03-13"}
  end

  test "an urgent criminal deadline names its own function in errors" do
    assert {:error, %Error{function: "legalDeadline.getUrgentCriminalDueDate"}} =
             LegalDeadline.get_urgent_criminal_due_date("x", 0, [])
  end

  test "refuses yearEndRecess like any unknown option" do
    for fun <- @all do
      assert {:error, %Error{rule: "C-OPT-1"}} = fun.("x", 0, nil, year_end_recess: false)
    end
  end

  test "checks the options, days, closedDays and date, in that order" do
    for fun <- @all do
      assert {:error, %Error{rule: "C-NORM-9"}} = fun.("x", 0, nil, uf: "XX")
      assert {:error, %Error{rule: "C-OPT-1"}} = fun.("x", 0, nil, other: 1)
      assert {:error, %Error{kind: :unsupported}} = fun.("x", 1, [], uf: "ES")

      for days <- [0, 1.5, "3", true, nil] do
        assert {:error, %Error{rule: "legalDeadline.R2"}} = fun.("x", days, nil, [])
      end

      # A hole in a list is no date.
      for closed <- [nil, "2026-03-02", ["2026-02-30"], [1], ["2026-03-19", nil]] do
        assert {:error, %Error{rule: "legalDeadline.R3", field: "closedDays"}} =
                 fun.("x", 1, closed, [])
      end

      assert {:error, %Error{kind: :invalid_input, rule: "legalDeadline.R1"}} =
               fun.("2026-02-30", 1, [], [])
    end
  end

  test "refuses a due day after 9999-12-31, at once for a huge count" do
    for fun <- @all, days <- [1, 10 ** 300] do
      assert {:error, %Error{kind: :out_of_range, rule: "legalDeadline.R14"}} =
               fun.("9999-12-31", days, [], [])
    end

    assert LegalDeadline.get_administrative_due_date("9999-12-30", 1, []) ==
             {:ok, "9999-12-31"}
  end

  test "get_civil_due_date! returns the day, and raises the error" do
    assert LegalDeadline.get_civil_due_date!("2026-03-02", 15, []) == "2026-03-23"

    error = assert_raise Error, fn -> LegalDeadline.get_civil_due_date!("2026-02-30", 1, []) end
    assert error.rule == "legalDeadline.R1"
  end

  test "get_criminal_due_date! returns the day, and raises the error" do
    assert LegalDeadline.get_criminal_due_date!("2026-03-05", 3, []) == "2026-03-09"

    error = assert_raise Error, fn -> LegalDeadline.get_criminal_due_date!("x", 1, []) end
    assert error.rule == "legalDeadline.R1"
  end

  test "get_urgent_criminal_due_date! returns the day, and raises the error" do
    assert LegalDeadline.get_urgent_criminal_due_date!("2025-12-17", 5, []) == "2025-12-22"

    error = assert_raise Error, fn -> LegalDeadline.get_urgent_criminal_due_date!("x", 0, []) end
    assert error.function == "legalDeadline.getUrgentCriminalDueDate"
  end

  test "get_administrative_due_date! returns the day, and raises the error" do
    assert LegalDeadline.get_administrative_due_date!("2026-04-11", 10, []) == "2026-04-22"

    error = assert_raise Error, fn -> LegalDeadline.get_administrative_due_date!("x", 1, [1]) end
    assert error.rule == "legalDeadline.R3"
  end
end
