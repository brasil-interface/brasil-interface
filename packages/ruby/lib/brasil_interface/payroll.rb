# frozen_string_literal: true

module BrasilInterface
  # Payroll: monthly employee INSS, withheld IRRF (with Lei 15.270/2025 reduction), and FGTS deposit (payroll.R1 to R7).
  module Payroll
    class InssInput < Data.define(:gross_salary, :month)
    end

    InssResult = Data.define(:contribution, :contribution_base, :ceiling, :effective_rate, :act)

    class IrpfInput < Data.define(:gross_salary, :month, :inss, :dependents, :alimony, :other_deductions)
      def initialize(gross_salary:, month:, inss: nil, dependents: nil, alimony: nil, other_deductions: nil)
        super
      end
    end

    IrpfResult = Data.define(:tax, :tax_before_reduction, :reduction, :taxable_base, :deduction_used, :used_simplified, :act)

    class FgtsInput < Data.define(:gross_salary, :category)
      def initialize(gross_salary:, category: nil)
        super
      end
    end

    FgtsResult = Data.define(:deposit, :rate, :act)

    class SalaryInput < Data.define(:gross_salary, :month, :dependents, :alimony, :other_deductions, :fgts_category)
      def initialize(gross_salary:, month:, dependents: nil, alimony: nil, other_deductions: nil, fgts_category: nil)
        super
      end
    end

    SalaryResult = Data.define(:gross_salary, :inss, :irpf, :net_salary, :fgts)

    InssBracket = Data.define(:lo, :hi, :rate_bps)
    InssTable = Data.define(:valid_from, :valid_until, :act, :ceiling, :brackets)
    IrpfBracket = Data.define(:up_to, :rate_bps, :parcel)
    IrpfTable = Data.define(
      :valid_from, :valid_until, :act, :dependent_deduction, :simplified_discount, :brackets,
      :reduction_zero_up_to, :reduction_max, :reduction_fade_up_to,
      :reduction_intercept, :reduction_slope_num, :reduction_slope_den
    )

    DECIMAL_RE = /\A(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?\z/
    MONTH_RE = /\A[0-9]{4}-(0[1-9]|1[0-2])\z/
    FGTS_ACT = "Lei nº 8.036/1990, art. 15"

    INSS_TABLES = [
      InssTable.new(
        valid_from: "2026-01",
        valid_until: "2026-12",
        act: "Portaria Interministerial MPS/MF nº 13/2026",
        ceiling: 847_555,
        brackets: [
          InssBracket.new(lo: 0, hi: 162_100, rate_bps: 750),
          InssBracket.new(lo: 162_100, hi: 290_284, rate_bps: 900),
          InssBracket.new(lo: 290_284, hi: 435_427, rate_bps: 1_200),
          InssBracket.new(lo: 435_427, hi: 847_555, rate_bps: 1_400)
        ].freeze
      )
    ].freeze #: Array[InssTable]

    IRPF_TABLES = [
      IrpfTable.new(
        valid_from: "2026-01",
        valid_until: "2026-12",
        act: "Lei nº 15.191/2025; Lei nº 15.270/2025",
        dependent_deduction: 18_959,
        simplified_discount: 60_720,
        brackets: [
          IrpfBracket.new(up_to: 242_880, rate_bps: 0, parcel: 0),
          IrpfBracket.new(up_to: 282_665, rate_bps: 750, parcel: 18_216),
          IrpfBracket.new(up_to: 375_105, rate_bps: 1_500, parcel: 39_416),
          IrpfBracket.new(up_to: 466_468, rate_bps: 2_250, parcel: 67_549),
          IrpfBracket.new(up_to: nil, rate_bps: 2_750, parcel: 90_873)
        ].freeze,
        reduction_zero_up_to: 500_000,
        reduction_max: 31_289,
        reduction_fade_up_to: 735_000,
        reduction_intercept: 97_862,
        reduction_slope_num: 133_145,
        reduction_slope_den: 1_000_000
      )
    ].freeze #: Array[IrpfTable]

    module_function

    # Computes the progressive employee INSS contribution for a reference month (payroll.R1 to R4).
    def calculate_inss(input)
      fn = "payroll.calculateInss"
      check_input(fn, input, InssInput)
      gross = parse_cents(fn, "grossSalary", input.gross_salary)
      month = parse_month(fn, input.month)
      table = find_inss_table(fn, month)
      contribution, base = compute_inss_cents(gross, table)
      effective_rate = gross.zero? ? 0 : div_half_up(contribution * 10_000, gross)
      InssResult.new(
        contribution: format_cents(contribution),
        contribution_base: format_cents(base),
        ceiling: format_cents(table.ceiling),
        effective_rate: format_cents(effective_rate),
        act: table.act
      )
    end

    # Computes monthly withheld IRRF income tax, including automatic simplified discount and Lei 15.270/2025 reduction.
    def calculate_irpf(input)
      fn = "payroll.calculateIrpf"
      check_input(fn, input, IrpfInput)
      gross = parse_cents(fn, "grossSalary", input.gross_salary)
      month = parse_month(fn, input.month)
      inss = input.inss.nil? ? nil : parse_cents(fn, "inss", input.inss)
      dependents = parse_dependents(fn, input.dependents)
      alimony = input.alimony.nil? ? 0 : parse_cents(fn, "alimony", input.alimony)
      other_deductions = input.other_deductions.nil? ? 0 : parse_cents(fn, "otherDeductions", input.other_deductions)
      inss_cents = inss || compute_inss_cents(gross, find_inss_table(fn, month))[0]
      compute_irpf_result(fn, gross, month, inss_cents, dependents, alimony, other_deductions)[0]
    end

    # Computes the monthly employer FGTS deposit (8% standard or 2% apprentice).
    def calculate_fgts(input)
      fn = "payroll.calculateFgts"
      check_input(fn, input, FgtsInput)
      gross = parse_cents(fn, "grossSalary", input.gross_salary)
      category = parse_fgts_category(fn, "category", input.category)
      deposit, rate = compute_fgts_cents(gross, category)
      FgtsResult.new(deposit: format_cents(deposit), rate: format_cents(rate), act: FGTS_ACT)
    end

    # Computes INSS, IRRF, net salary, and employer FGTS deposit for a monthly salary.
    def calculate_salary(input)
      fn = "payroll.calculateSalary"
      check_input(fn, input, SalaryInput)
      gross = parse_cents(fn, "grossSalary", input.gross_salary)
      month = parse_month(fn, input.month)
      dependents = parse_dependents(fn, input.dependents)
      alimony = input.alimony.nil? ? 0 : parse_cents(fn, "alimony", input.alimony)
      other_deductions = input.other_deductions.nil? ? 0 : parse_cents(fn, "otherDeductions", input.other_deductions)
      category = parse_fgts_category(fn, "fgtsCategory", input.fgts_category)
      inss_cents, = compute_inss_cents(gross, find_inss_table(fn, month))
      irpf_res, irpf_cents = compute_irpf_result(fn, gross, month, inss_cents, dependents, alimony, other_deductions)
      fgts_cents, = compute_fgts_cents(gross, category)
      SalaryResult.new(
        gross_salary: format_cents(gross),
        inss: format_cents(inss_cents),
        irpf: irpf_res.tax,
        net_salary: format_cents(gross - inss_cents - irpf_cents),
        fgts: format_cents(fgts_cents)
      )
    end

    def check_input(fn, input, klass)
      raise Error.bad_argument(fn, "fields", "payroll.R1", "fields must be a record") unless input.is_a?(klass)
    end

    def parse_cents(fn, field, value)
      text = Normalise.text(value)
      if text.nil? || !DECIMAL_RE.match?(text)
        raise Error.bad_argument(fn, field, "payroll.R1", "#{field} must be a non-negative decimal with at most 2 decimal places")
      end

      int_part, frac_part = text.split(".", 2)
      int_part.to_i * 100 + (frac_part || "").ljust(2, "0").to_i
    end

    def format_cents(cents)
      "#{cents / 100}.#{(cents % 100).to_s.rjust(2, "0")}"
    end

    def div_half_up(num, den)
      (num + den / 2) / den
    end

    def parse_month(fn, value)
      text = Normalise.text(value)
      if text.nil? || !MONTH_RE.match?(text)
        raise Error.bad_argument(fn, "month", "payroll.R2", "month must be in YYYY-MM format")
      end

      text
    end

    def parse_dependents(fn, value)
      return 0 if value.nil?
      return value if value.is_a?(Integer) && value >= 0

      raise Error.bad_argument(fn, "dependents", "payroll.R5", "dependents must be a non-negative integer")
    end

    def parse_fgts_category(fn, field, value)
      category = value.nil? ? "standard" : value
      return category if category == "standard" || category == "apprentice"

      raise Error.bad_argument(fn, field, "payroll.R6", "#{field} must be 'standard' or 'apprentice'")
    end

    def compute_fgts_cents(gross, category)
      rate_pct = (category == "apprentice") ? 2 : 8
      [(gross * rate_pct) / 100, rate_pct * 100]
    end

    def compute_irpf_result(fn, gross, month, inss_cents, dependents, alimony, other_deductions)
      table = find_irpf_table(fn, month)
      legal_deductions = inss_cents + dependents * table.dependent_deduction + alimony + other_deductions
      used_simplified = table.simplified_discount > legal_deductions
      deduction_used = used_simplified ? table.simplified_discount : legal_deductions
      taxable_base = (gross > deduction_used) ? gross - deduction_used : 0
      tax_before_reduction = compute_irpf_before_reduction(taxable_base, table)
      reduction = compute_irpf_reduction(gross, tax_before_reduction, table)
      tax = tax_before_reduction - reduction
      result = IrpfResult.new(
        tax: format_cents(tax),
        tax_before_reduction: format_cents(tax_before_reduction),
        reduction: format_cents(reduction),
        taxable_base: format_cents(taxable_base),
        deduction_used: format_cents(deduction_used),
        used_simplified:,
        act: table.act
      )
      [result, tax]
    end

    def find_inss_table(fn, month)
      table = INSS_TABLES.find { |t| month.between?(t.valid_from, t.valid_until) }
      return table unless table.nil?

      raise Error.new(:out_of_range, fn, "payroll.R3", "#{fn}: no official INSS table for month #{month}")
    end

    def find_irpf_table(fn, month)
      table = IRPF_TABLES.find { |t| month.between?(t.valid_from, t.valid_until) }
      return table unless table.nil?

      raise Error.new(:out_of_range, fn, "payroll.R3", "#{fn}: no official IRPF table for month #{month}")
    end

    def compute_inss_cents(gross_cents, table)
      base = (gross_cents < table.ceiling) ? gross_cents : table.ceiling
      total = 0
      table.brackets.each do |b|
        next unless base > b.lo

        upper = (base < b.hi) ? base : b.hi
        total += ((upper - b.lo) * b.rate_bps) / 10_000
      end
      [total, base]
    end

    def compute_irpf_before_reduction(taxable_base, table)
      tax_before = 0
      table.brackets.each do |b|
        up_to = b.up_to
        next unless up_to.nil? || taxable_base <= up_to

        raw = div_half_up(taxable_base * b.rate_bps, 10_000) - b.parcel
        tax_before = raw.positive? ? raw : 0
        break
      end
      tax_before
    end

    def compute_irpf_reduction(gross, tax_before_reduction, table)
      if gross <= table.reduction_zero_up_to
        [tax_before_reduction, table.reduction_max].min
      elsif gross <= table.reduction_fade_up_to
        num = table.reduction_intercept * table.reduction_slope_den - gross * table.reduction_slope_num
        raw_reduction = [div_half_up(num, table.reduction_slope_den), 0].max
        [tax_before_reduction, raw_reduction].min
      else
        0
      end
    end

    private_class_method :check_input, :parse_cents, :format_cents, :div_half_up, :parse_month, :parse_dependents,
      :parse_fgts_category, :compute_fgts_cents, :compute_irpf_result, :find_inss_table, :find_irpf_table,
      :compute_inss_cents, :compute_irpf_before_reduction, :compute_irpf_reduction
    private_constant :InssBracket, :InssTable, :IrpfBracket, :IrpfTable, :DECIMAL_RE, :MONTH_RE, :FGTS_ACT,
      :INSS_TABLES, :IRPF_TABLES
  end
end
