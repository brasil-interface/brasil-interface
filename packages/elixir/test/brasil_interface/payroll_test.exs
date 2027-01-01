# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.PayrollTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.Payroll
  alias BrasilInterface.Payroll.FgtsInput
  alias BrasilInterface.Payroll.FgtsResult
  alias BrasilInterface.Payroll.InssInput
  alias BrasilInterface.Payroll.InssResult
  alias BrasilInterface.Payroll.IrpfInput
  alias BrasilInterface.Payroll.IrpfResult
  alias BrasilInterface.Payroll.SalaryInput
  alias BrasilInterface.Payroll.SalaryResult
  alias BrasilInterface.Registry

  test "calculate_inss computes progressive brackets, ceiling, zero and decimal shapes" do
    assert {:ok,
            %InssResult{
              contribution: "0.00",
              contribution_base: "0.00",
              ceiling: "8475.55",
              effective_rate: "0.00",
              act: "Portaria Interministerial MPS/MF nº 13/2026"
            }} = Payroll.calculate_inss(%InssInput{gross_salary: "0", month: "2026-06"})

    assert %InssResult{contribution: "121.57", effective_rate: "7.50"} =
             Payroll.calculate_inss!(%InssInput{gross_salary: "1621.0", month: "2026-01"})

    assert %InssResult{contribution: "641.50", effective_rate: "10.69"} =
             Payroll.calculate_inss!(%InssInput{gross_salary: "6000.00", month: "2026-06"})

    assert %InssResult{
             contribution: "988.07",
             contribution_base: "8475.55",
             effective_rate: "9.88"
           } =
             Payroll.calculate_inss!(%InssInput{gross_salary: "10000.00", month: "2026-12"})
  end

  test "calculate_inss validates input, grossSalary, month and table range" do
    assert {:error, %Error{kind: :invalid_argument, field: "fields", rule: "payroll.R1"}} =
             Payroll.calculate_inss(%{gross_salary: "5000.00", month: "2026-06"})

    for bad <- [nil, 100, "-1.00", "01.00", "1.234", "1000000000000000", <<0xFF, 0xFE>>] do
      assert {:error, %Error{kind: :invalid_argument, field: "grossSalary", rule: "payroll.R1"}} =
               Payroll.calculate_inss(%InssInput{gross_salary: bad, month: "2026-06"})
    end

    for bad <- [nil, 202_606, "2026-00", "2026-13", "2026/06", <<0xFF, 0xFE>>] do
      assert {:error, %Error{kind: :invalid_argument, field: "month", rule: "payroll.R2"}} =
               Payroll.calculate_inss(%InssInput{gross_salary: "5000.00", month: bad})
    end

    assert {:error, %Error{kind: :out_of_range, rule: "payroll.R3"}} =
             Payroll.calculate_inss(%InssInput{gross_salary: "5000.00", month: "2027-01"})

    assert_raise Error, fn ->
      Payroll.calculate_inss!(%InssInput{gross_salary: "5000.00", month: "2025-12"})
    end
  end

  test "calculate_irpf applies simplified discount, legal deductions and Lei 15.270/2025 reduction" do
    assert %IrpfResult{
             tax: "0.00",
             tax_before_reduction: "312.89",
             reduction: "312.89",
             taxable_base: "4392.80",
             deduction_used: "607.20",
             used_simplified: true,
             act: "Lei nº 15.191/2025; Lei nº 15.270/2025"
           } = Payroll.calculate_irpf!(%IrpfInput{gross_salary: "5000.00", month: "2026-06"})

    assert %IrpfResult{
             tax: "385.11",
             tax_before_reduction: "564.86",
             reduction: "179.75",
             taxable_base: "5358.50",
             deduction_used: "641.50",
             used_simplified: false
           } = Payroll.calculate_irpf!(%IrpfInput{gross_salary: "6000.00", month: "2026-06"})

    # Lei 15.270/2025 linear reduction rounds the product half-up (932.015 -> 932.02), then subtracts
    assert %IrpfResult{reduction: "46.60"} =
             Payroll.calculate_irpf!(%IrpfInput{gross_salary: "7000.00", month: "2026-06"})

    assert %IrpfResult{
             tax: "1569.55",
             tax_before_reduction: "1569.55",
             reduction: "0.00",
             taxable_base: "9011.93",
             deduction_used: "988.07",
             used_simplified: false
           } = Payroll.calculate_irpf!(%IrpfInput{gross_salary: "10000.00", month: "2026-06"})

    # Deductions exceed gross salary -> taxable base clamped to zero
    assert %IrpfResult{tax: "0.00", taxable_base: "0.00", reduction: "0.00"} =
             Payroll.calculate_irpf!(%IrpfInput{
               gross_salary: "500.00",
               month: "2026-06",
               inss: "0.00",
               dependents: 2,
               alimony: "100.00",
               other_deductions: "50.00"
             })

    # Explicit legal deductions beat simplified discount
    assert %IrpfResult{used_simplified: false, deduction_used: "1079.18"} =
             Payroll.calculate_irpf!(%IrpfInput{
               gross_salary: "5000.00",
               month: "2026-06",
               inss: "400.00",
               dependents: 2,
               alimony: "200.00",
               other_deductions: "100.00"
             })
  end

  test "calculate_irpf validates input, dependents, optional decimals and table range" do
    assert {:error, %Error{kind: :invalid_argument, field: "fields", rule: "payroll.R1"}} =
             Payroll.calculate_irpf("bad")

    for bad <- [-1, 1.5, "1", true] do
      assert {:error, %Error{kind: :invalid_argument, field: "dependents", rule: "payroll.R5"}} =
               Payroll.calculate_irpf(%IrpfInput{
                 gross_salary: "5000.00",
                 month: "2026-06",
                 dependents: bad
               })
    end

    assert {:error, %Error{kind: :invalid_argument, field: "alimony", rule: "payroll.R1"}} =
             Payroll.calculate_irpf(%IrpfInput{
               gross_salary: "5000.00",
               month: "2026-06",
               alimony: "-1"
             })

    assert {:error, %Error{kind: :invalid_argument, field: "otherDeductions", rule: "payroll.R1"}} =
             Payroll.calculate_irpf(%IrpfInput{
               gross_salary: "5000.00",
               month: "2026-06",
               other_deductions: "1.999"
             })

    assert {:error, %Error{kind: :invalid_argument, field: "inss", rule: "payroll.R1"}} =
             Payroll.calculate_irpf(%IrpfInput{
               gross_salary: "5000.00",
               month: "2027-01",
               inss: "bad"
             })

    # Optional deductions are validated before table lookup
    assert {:error, %Error{kind: :invalid_argument, field: "dependents", rule: "payroll.R5"}} =
             Payroll.calculate_irpf(%IrpfInput{
               gross_salary: "5000.00",
               month: "2027-01",
               dependents: -1
             })

    assert {:error, %Error{kind: :invalid_argument, field: "alimony", rule: "payroll.R1"}} =
             Payroll.calculate_irpf(%IrpfInput{
               gross_salary: "5000.00",
               month: "2027-01",
               alimony: "bad"
             })

    assert {:error, %Error{kind: :invalid_argument, field: "otherDeductions", rule: "payroll.R1"}} =
             Payroll.calculate_irpf(%IrpfInput{
               gross_salary: "5000.00",
               month: "2027-01",
               other_deductions: "bad"
             })

    assert {:error, %Error{kind: :out_of_range, rule: "payroll.R3"}} =
             Payroll.calculate_irpf(%IrpfInput{
               gross_salary: "5000.00",
               month: "2027-01",
               inss: "500.00"
             })

    assert {:error, %Error{kind: :out_of_range, rule: "payroll.R3"}} =
             Payroll.calculate_irpf(%IrpfInput{gross_salary: "5000.00", month: "2027-01"})

    assert_raise Error, fn ->
      Payroll.calculate_irpf!(%IrpfInput{gross_salary: "5000.00", month: "2027-01"})
    end
  end

  test "calculate_fgts handles default, standard, apprentice and errors" do
    assert {:ok, %FgtsResult{deposit: "480.00", rate: "8.00", act: "Lei nº 8.036/1990, art. 15"}} =
             Payroll.calculate_fgts(%FgtsInput{gross_salary: "6000.00"})

    assert %FgtsResult{deposit: "480.00", rate: "8.00"} =
             Payroll.calculate_fgts!(%FgtsInput{gross_salary: "6000.00", category: "standard"})

    assert %FgtsResult{deposit: "32.42", rate: "2.00"} =
             Payroll.calculate_fgts!(%FgtsInput{gross_salary: "1621.00", category: "apprentice"})

    # Truncates to 2 decimal places: 100.01 * 8% = 8.0008 -> 8.00
    assert %FgtsResult{deposit: "8.00"} =
             Payroll.calculate_fgts!(%FgtsInput{gross_salary: "100.01"})

    assert {:error, %Error{kind: :invalid_argument, field: "category", rule: "payroll.R6"}} =
             Payroll.calculate_fgts(%FgtsInput{gross_salary: "1621.00", category: "unknown"})

    assert {:error, %Error{kind: :invalid_argument, field: "fields", rule: "payroll.R1"}} =
             Payroll.calculate_fgts(nil)

    assert_raise Error, fn ->
      Payroll.calculate_fgts!(%FgtsInput{gross_salary: "1621.00", category: "unknown"})
    end
  end

  test "calculate_salary combines INSS, IRRF, net salary and FGTS" do
    assert {:ok,
            %SalaryResult{
              gross_salary: "6000.00",
              inss: "641.50",
              irpf: "385.11",
              net_salary: "4973.39",
              fgts: "480.00"
            }} = Payroll.calculate_salary(%SalaryInput{gross_salary: "6000.00", month: "2026-06"})

    assert %SalaryResult{fgts: "32.42", inss: "121.57", irpf: "0.00", net_salary: "1499.43"} =
             Payroll.calculate_salary!(%SalaryInput{
               gross_salary: "1621.00",
               month: "2026-06",
               dependents: 1,
               alimony: "0.00",
               other_deductions: "0.00",
               fgts_category: "apprentice"
             })

    assert {:error,
            %Error{
              kind: :invalid_argument,
              function: "payroll.calculateSalary",
              field: "fields",
              rule: "payroll.R1"
            }} = Payroll.calculate_salary(nil)

    assert {:error,
            %Error{
              kind: :out_of_range,
              function: "payroll.calculateSalary",
              rule: "payroll.R3"
            }} = Payroll.calculate_salary(%SalaryInput{gross_salary: "6000.00", month: "2027-01"})

    assert {:error,
            %Error{
              kind: :invalid_argument,
              function: "payroll.calculateSalary",
              field: "dependents",
              rule: "payroll.R5"
            }} =
             Payroll.calculate_salary(%SalaryInput{
               gross_salary: "6000.00",
               month: "2026-06",
               dependents: -1
             })

    assert {:error,
            %Error{
              kind: :invalid_argument,
              function: "payroll.calculateSalary",
              field: "fgtsCategory",
              rule: "payroll.R6"
            }} =
             Payroll.calculate_salary(%SalaryInput{
               gross_salary: "6000.00",
               month: "2026-06",
               fgts_category: "unknown"
             })

    assert_raise Error, fn ->
      Payroll.calculate_salary!(%SalaryInput{gross_salary: "6000.00", month: "2027-01"})
    end
  end

  test "registry dispatches all payroll functions and rejects unknown ids" do
    checks = [
      {"payroll.calculateInss", [%{"grossSalary" => "6000.00", "month" => "2026-06"}],
       Payroll.calculate_inss(%InssInput{gross_salary: "6000.00", month: "2026-06"})},
      {"payroll.calculateIrpf", [%{"grossSalary" => "6000.00", "month" => "2026-06"}],
       Payroll.calculate_irpf(%IrpfInput{gross_salary: "6000.00", month: "2026-06"})},
      {"payroll.calculateFgts", [%{"grossSalary" => "6000.00"}],
       Payroll.calculate_fgts(%FgtsInput{gross_salary: "6000.00"})},
      {"payroll.calculateSalary", [%{"grossSalary" => "6000.00", "month" => "2026-06"}],
       Payroll.calculate_salary(%SalaryInput{gross_salary: "6000.00", month: "2026-06"})}
    ]

    for {id, args, expected} <- checks do
      assert {:ok, {call, 1, []}} = Registry.fetch(id)
      assert call.(args, []) == expected, id
    end

    assert Registry.fetch("payroll.nope") == :error
  end
end
