defmodule BrasilInterface.TerminationTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.Eval
  alias BrasilInterface.Registry
  alias BrasilInterface.Termination
  alias BrasilInterface.Termination.Input
  alias BrasilInterface.Termination.Result

  defp base_input(overrides \\ []) do
    struct!(
      Input,
      Keyword.merge(
        [
          gross_salary: "3000.00",
          admission_date: "2024-01-15",
          termination_date: "2026-06-15",
          termination_type: "dismissal_without_cause",
          notice_mode: "indemnified",
          fgts_balance: "7200.00"
        ],
        overrides
      )
    )
  end

  defp calc(overrides) do
    overrides
    |> base_input()
    |> Termination.calculate()
  end

  test "computes all four termination types" do
    assert {:ok,
            %Result{
              salary_balance: "1500.00",
              notice_days: 36,
              notice_pay: "3600.00",
              thirteenth_proportional: "1750.00",
              proportional_vacation: "1500.00",
              proportional_vacation_third: "500.00",
              expired_vacation: "0.00",
              expired_vacation_third: "0.00",
              total_gross: "8850.00",
              fgts_fine: "2880.00"
            }} = calc([])

    assert %Result{notice_pay: "1800.00", total_gross: "7050.00", fgts_fine: "1440.00"} =
             [termination_type: "mutual_agreement"]
             |> base_input()
             |> Termination.calculate!()

    assert {:ok,
            %Result{
              notice_days: 30,
              notice_pay: "0.00",
              thirteenth_proportional: "1500.00",
              proportional_vacation: "1250.00",
              proportional_vacation_third: "416.67",
              total_gross: "4666.67",
              fgts_fine: "0.00"
            }} = calc(termination_type: "resignation", notice_mode: "worked")

    assert {:ok,
            %Result{
              notice_days: 0,
              notice_pay: "0.00",
              thirteenth_proportional: "0.00",
              proportional_vacation: "0.00",
              proportional_vacation_third: "0.00",
              total_gross: "1500.00",
              fgts_fine: "0.00"
            }} = calc(termination_type: "dismissal_for_cause", notice_mode: "waived")
  end

  test "handles optional fields, decimals without fraction, day 31 cap, and 90-day notice cap" do
    assert {:ok, result} =
             calc(
               gross_salary: "3000",
               admission_date: "2000-01-31",
               termination_date: "2026-01-31",
               notice_mode: "worked",
               expired_vacation_periods: 2,
               fgts_balance: nil
             )

    assert result == %Result{
             salary_balance: "3000.00",
             notice_days: 90,
             notice_pay: "0.00",
             thirteenth_proportional: "250.00",
             proportional_vacation: "0.00",
             proportional_vacation_third: "0.00",
             expired_vacation: "6000.00",
             expired_vacation_third: "2000.00",
             total_gross: "11250.00",
             fgts_fine: "0.00"
           }

    assert {:ok, %Result{fgts_fine: "0.00", expired_vacation: "0.00"}} =
             calc(
               gross_salary: "3000.5",
               expired_vacation_periods: nil,
               fgts_balance: nil,
               termination_type: "resignation"
             )
  end

  test "handles same-year admission, 15-day avos boundaries, month borrow, and leap-day clamping" do
    # Admitted mid-month with < 15 days in admission month, terminated after < 15 days in end month.
    assert {:ok, r1} =
             calc(
               admission_date: "2026-01-20",
               termination_date: "2026-03-10",
               termination_type: "resignation",
               notice_mode: "worked",
               fgts_balance: "0.00"
             )

    # Jan: 12 days (<15), Feb: 28 days (>=15), Mar: 10 days (<15) -> 1 avo 13th
    # Vacation: Jan 20 -> Feb 20 (1 month), rem = 18 days (>=15) -> 2 avos vacation
    assert r1.thirteenth_proportional == "250.00"
    assert r1.proportional_vacation == "500.00"

    # Leap-day admission clamped to Feb 28 in non-leap year, end_date.day < anniv.day
    assert {:ok, r2} =
             calc(
               admission_date: "2024-02-29",
               termination_date: "2026-02-27",
               termination_type: "dismissal_without_cause",
               notice_mode: "worked",
               fgts_balance: "1000.00"
             )

    # Completed years = 1 (Feb 27 < Feb 29), anniv = 2025-02-28, eff_end = 2026-02-27
    # raw_months = 12 -> borrow 1 -> 11 months, rem_days = 30 (>=15) -> 12 avos
    assert r2.notice_days == 33
    assert r2.proportional_vacation == "3000.00"
    assert r2.fgts_fine == "400.00"
  end

  test "handles inclusive vacation fraction, same-month tenure, and cross-year/anniversary projection" do
    # Inclusive vacation fraction: anchor 2026-06-15 to eff_end 2026-06-29 is 15 days inclusive -> 6 avos.
    assert {:ok, vac_15} =
             calc(
               admission_date: "2026-01-15",
               termination_date: "2026-06-29",
               termination_type: "resignation",
               notice_mode: "worked",
               fgts_balance: "0.00"
             )

    assert vac_15.proportional_vacation == "1500.00"

    # Same-month admission and termination uses inclusive day count, capped at 30.
    assert {:ok, same_month} =
             calc(
               admission_date: "2026-06-10",
               termination_date: "2026-06-20",
               termination_type: "resignation",
               notice_mode: "worked",
               fgts_balance: "0.00"
             )

    assert same_month.salary_balance == "1100.00"

    assert {:ok, same_month_cap} =
             calc(
               admission_date: "2026-01-01",
               termination_date: "2026-01-31",
               termination_type: "resignation",
               notice_mode: "worked",
               fgts_balance: "0.00"
             )

    assert same_month_cap.salary_balance == "3000.00"

    # Full February pays 30/30 for prior admission or same-month from day 1; partial Feb is actual days.
    assert {:ok, feb_prior} =
             calc(
               admission_date: "2024-01-15",
               termination_date: "2026-02-28",
               termination_type: "resignation",
               notice_mode: "worked",
               fgts_balance: "0.00"
             )

    assert feb_prior.salary_balance == "3000.00"

    assert {:ok, feb_leap_full} =
             calc(
               admission_date: "2024-02-01",
               termination_date: "2024-02-29",
               termination_type: "resignation",
               notice_mode: "worked",
               fgts_balance: "0.00"
             )

    assert feb_leap_full.salary_balance == "3000.00"

    assert {:ok, feb_partial} =
             calc(
               admission_date: "2026-02-10",
               termination_date: "2026-02-28",
               termination_type: "resignation",
               notice_mode: "worked",
               fgts_balance: "0.00"
             )

    assert feb_partial.salary_balance == "1900.00"

    # Notice projection crossing both year boundary (2025 -> 2026) and anniversary (2026-01-15).
    # 33 days notice projects 2025-12-20 to 2026-01-22: 13th = 13 avos, vacation = 12 avos.
    assert {:ok, cross} =
             calc(
               admission_date: "2024-01-15",
               termination_date: "2025-12-20",
               termination_type: "dismissal_without_cause",
               notice_mode: "indemnified",
               fgts_balance: "0.00"
             )

    assert cross.notice_days == 33
    assert cross.thirteenth_proportional == "3250.00"
    assert cross.proportional_vacation == "3000.00"
  end

  test "validates fields and error kinds/rules/fields" do
    cases = [
      {base_input(gross_salary: "-10.00"), "grossSalary", "termination.R1"},
      {base_input(gross_salary: "10.123"), "grossSalary", "termination.R1"},
      {base_input(gross_salary: "01.00"), "grossSalary", "termination.R1"},
      {base_input(gross_salary: 100), "grossSalary", "termination.R1"},
      {base_input(admission_date: "2024-02-30"), "admissionDate", "termination.R1"},
      {base_input(admission_date: "0000-01-01"), "admissionDate", "termination.R1"},
      {base_input(admission_date: nil), "admissionDate", "termination.R1"},
      {base_input(termination_date: "bad"), "terminationDate", "termination.R1"},
      {base_input(admission_date: "2026-06-15", termination_date: "2024-01-15"),
       "terminationDate", "termination.R1"},
      {base_input(termination_type: "unknown"), "terminationType", "termination.R2"},
      {base_input(termination_type: nil), "terminationType", "termination.R2"},
      {base_input(notice_mode: "invalid"), "noticeMode", "termination.R2"},
      {base_input(expired_vacation_periods: -1), "expiredVacationPeriods", "termination.R1"},
      {base_input(expired_vacation_periods: 1.5), "expiredVacationPeriods", "termination.R1"},
      {base_input(fgts_balance: "abc"), "fgtsBalance", "termination.R1"}
    ]

    for {input, field, rule} <- cases do
      assert {:error,
              %Error{
                kind: :invalid_argument,
                function: "termination.calculate",
                field: ^field,
                rule: ^rule
              }} = Termination.calculate(input)
    end

    assert {:error,
            %Error{
              kind: :invalid_argument,
              function: "termination.calculate",
              field: "fields",
              rule: "termination.R1"
            }} = Termination.calculate(%{})

    assert_raise Error, fn ->
      [gross_salary: "bad"]
      |> base_input()
      |> Termination.calculate!()
    end
  end

  test "registry dispatches termination.calculate and rejects unknown ids and fields" do
    assert {:ok, {call, 1, []}} = Registry.fetch("termination.calculate")
    assert Registry.fetch("termination.nope") == :error

    wire_input = %{
      "grossSalary" => "3000.00",
      "admissionDate" => "2024-01-15",
      "terminationDate" => "2026-06-15",
      "terminationType" => "dismissal_without_cause",
      "noticeMode" => "indemnified",
      "fgtsBalance" => "7200.00"
    }

    assert call.([wire_input], []) == Termination.calculate(base_input())

    unknown_req =
      JSON.encode!(%{
        "fn" => "termination.calculate",
        "args" => [Map.put(wire_input, "extra", 1)],
        "options" => %{}
      })

    assert %{
             "error" => %{
               "kind" => "invalid_argument",
               "field" => "extra",
               "rule" => "C-OPT-1"
             }
           } = Eval.respond(unknown_req)

    non_map_req =
      JSON.encode!(%{
        "fn" => "termination.calculate",
        "args" => ["nope"],
        "options" => %{}
      })

    assert %{
             "error" => %{
               "kind" => "invalid_argument",
               "field" => "fields",
               "rule" => "termination.R1"
             }
           } = Eval.respond(non_map_req)
  end
end
