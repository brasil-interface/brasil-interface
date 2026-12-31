# frozen_string_literal: true

require "test_helper"

class PayrollTest < Minitest::Test
  Payroll = BrasilInterface::Payroll

  def test_inss_zero_salary
    zero = Payroll.calculate_inss(Payroll::InssInput.new(gross_salary: "0.00", month: "2026-06"))

    assert_equal ["0.00", "0.00", "8475.55"], [zero.contribution, zero.effective_rate, zero.ceiling]
  end

  def test_inss_floor_without_decimals
    floor = Payroll.calculate_inss(Payroll::InssInput.new(gross_salary: "1621", month: "2026-01"))

    assert_equal ["121.57", "7.50"], [floor.contribution, floor.effective_rate]
  end

  def test_inss_above_ceiling
    above = Payroll.calculate_inss(Payroll::InssInput.new(gross_salary: "10000.00", month: "2026-12"))

    assert_equal ["988.07", "8475.55", "9.88"], [above.contribution, above.contribution_base, above.effective_rate]
  end

  def test_inss_rejects_bad_input_and_gross_salary
    assert_error(:invalid_argument, "payroll.calculateInss", "payroll.R1", field: "fields") do
      Payroll.calculate_inss("not a record")
    end
    assert_error(:invalid_argument, "payroll.calculateInss", "payroll.R1", field: "grossSalary") do
      Payroll.calculate_inss(Payroll::InssInput.new(gross_salary: "-1.00", month: "2026-06"))
    end
    assert_error(:invalid_argument, "payroll.calculateInss", "payroll.R1", field: "grossSalary") do
      Payroll.calculate_inss(Payroll::InssInput.new(gross_salary: 1000, month: "2026-06"))
    end
  end

  def test_inss_rejects_bad_month_and_missing_table
    assert_error(:invalid_argument, "payroll.calculateInss", "payroll.R2", field: "month") do
      Payroll.calculate_inss(Payroll::InssInput.new(gross_salary: "5000.00", month: "2026-13"))
    end
    assert_error(:out_of_range, "payroll.calculateInss", "payroll.R3") do
      Payroll.calculate_inss(Payroll::InssInput.new(gross_salary: "5000.00", month: "2027-01"))
    end
  end

  def test_irpf_simplified_and_zero_base
    simplified = Payroll.calculate_irpf(Payroll::IrpfInput.new(gross_salary: "5000.00", month: "2026-06"))

    assert_equal ["0.00", "312.89", "312.89", true],
      [simplified.tax, simplified.tax_before_reduction, simplified.reduction, simplified.used_simplified]

    zero_base = Payroll.calculate_irpf(Payroll::IrpfInput.new(gross_salary: "500.00", month: "2026-06"))

    assert_equal ["0.00", "0.00"], [zero_base.taxable_base, zero_base.tax]
  end

  def test_irpf_legal_deductions
    legal = Payroll.calculate_irpf(
      Payroll::IrpfInput.new(
        gross_salary: "6000.00",
        month: "2026-06",
        inss: "641.50",
        dependents: 1,
        alimony: "100.00",
        other_deductions: "50.00"
      )
    )

    assert_equal [false, "981.09", "5018.91"], [legal.used_simplified, legal.deduction_used, legal.taxable_base]
  end

  def test_irpf_fade_out_and_above_fade
    fade_mid = Payroll.calculate_irpf(Payroll::IrpfInput.new(gross_salary: "7000.00", month: "2026-06"))

    assert_equal "46.61", fade_mid.reduction

    fade_zero = Payroll.calculate_irpf(Payroll::IrpfInput.new(gross_salary: "7350.00", month: "2026-06"))

    assert_equal "0.00", fade_zero.reduction

    above_fade = Payroll.calculate_irpf(Payroll::IrpfInput.new(gross_salary: "10000.00", month: "2026-06"))

    assert_equal ["1569.55", "0.00"], [above_fade.tax, above_fade.reduction]
  end

  def test_irpf_validates_deductions_before_table_lookup
    assert_error(:invalid_argument, "payroll.calculateIrpf", "payroll.R5", field: "dependents") do
      Payroll.calculate_irpf(Payroll::IrpfInput.new(gross_salary: "5000.00", month: "2027-01", dependents: -1))
    end
    assert_error(:invalid_argument, "payroll.calculateIrpf", "payroll.R1", field: "alimony") do
      Payroll.calculate_irpf(Payroll::IrpfInput.new(gross_salary: "5000.00", month: "2027-01", alimony: "-1.00"))
    end
    assert_error(:invalid_argument, "payroll.calculateIrpf", "payroll.R1", field: "otherDeductions") do
      Payroll.calculate_irpf(Payroll::IrpfInput.new(gross_salary: "5000.00", month: "2027-01", other_deductions: "-1.00"))
    end
  end

  def test_irpf_errors
    assert_error(:invalid_argument, "payroll.calculateIrpf", "payroll.R5", field: "dependents") do
      Payroll.calculate_irpf(Payroll::IrpfInput.new(gross_salary: "5000.00", month: "2026-06", dependents: -1))
    end
    assert_error(:invalid_argument, "payroll.calculateIrpf", "payroll.R5", field: "dependents") do
      Payroll.calculate_irpf(Payroll::IrpfInput.new(gross_salary: "5000.00", month: "2026-06", dependents: "1"))
    end
    assert_error(:out_of_range, "payroll.calculateIrpf", "payroll.R3") do
      Payroll.calculate_irpf(Payroll::IrpfInput.new(gross_salary: "5000.00", month: "2025-12", inss: "500.00"))
    end
  end

  def test_fgts_categories_and_error
    standard = Payroll.calculate_fgts(Payroll::FgtsInput.new(gross_salary: "6000.00"))

    assert_equal ["480.00", "8.00"], [standard.deposit, standard.rate]

    apprentice = Payroll.calculate_fgts(Payroll::FgtsInput.new(gross_salary: "1621.00", category: "apprentice"))

    assert_equal ["32.42", "2.00"], [apprentice.deposit, apprentice.rate]

    assert_error(:invalid_argument, "payroll.calculateFgts", "payroll.R6", field: "category") do
      Payroll.calculate_fgts(Payroll::FgtsInput.new(gross_salary: "1621.00", category: "unknown"))
    end
  end

  def test_salary
    salary = Payroll.calculate_salary(Payroll::SalaryInput.new(gross_salary: "6000.00", month: "2026-06"))

    assert_equal ["641.50", "385.11", "4973.39", "480.00"],
      [salary.inss, salary.irpf, salary.net_salary, salary.fgts]
  end

  def test_salary_reports_own_function_and_fgts_category_field
    assert_error(:invalid_argument, "payroll.calculateSalary", "payroll.R6", field: "fgtsCategory") do
      Payroll.calculate_salary(Payroll::SalaryInput.new(gross_salary: "6000.00", month: "2026-06", fgts_category: "bad"))
    end
    assert_error(:invalid_argument, "payroll.calculateSalary", "payroll.R5", field: "dependents") do
      Payroll.calculate_salary(Payroll::SalaryInput.new(gross_salary: "6000.00", month: "2026-06", dependents: -1))
    end
    assert_error(:out_of_range, "payroll.calculateSalary", "payroll.R3") do
      Payroll.calculate_salary(Payroll::SalaryInput.new(gross_salary: "6000.00", month: "2027-01"))
    end
  end

  def test_calculate_salary_with_deductions
    res = BrasilInterface::Payroll.calculate_salary(
      BrasilInterface::Payroll::SalaryInput.new(
        gross_salary: "6000.00",
        month: "2026-06",
        dependents: 1,
        alimony: "200.00",
        other_deductions: "100.00"
      )
    )

    assert_equal "641.50", res.inss
  end
end
