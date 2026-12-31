# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Payroll.InssInput do
  @moduledoc "Input for `BrasilInterface.Payroll.calculate_inss/1`."
  @enforce_keys [:gross_salary, :month]
  defstruct @enforce_keys
  @type t :: %__MODULE__{gross_salary: String.t() | nil, month: String.t() | nil}
end

defmodule BrasilInterface.Payroll.InssResult do
  @moduledoc "Result of `BrasilInterface.Payroll.calculate_inss/1`."
  @enforce_keys [:contribution, :contribution_base, :ceiling, :effective_rate, :act]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          contribution: String.t(),
          contribution_base: String.t(),
          ceiling: String.t(),
          effective_rate: String.t(),
          act: String.t()
        }
end

defmodule BrasilInterface.Payroll.IrpfInput do
  @moduledoc "Input for `BrasilInterface.Payroll.calculate_irpf/1`."
  @enforce_keys [:gross_salary, :month]
  defstruct [:gross_salary, :month, :inss, :dependents, :alimony, :other_deductions]

  @type t :: %__MODULE__{
          gross_salary: String.t() | nil,
          month: String.t() | nil,
          inss: String.t() | nil,
          dependents: integer() | nil,
          alimony: String.t() | nil,
          other_deductions: String.t() | nil
        }
end

defmodule BrasilInterface.Payroll.IrpfResult do
  @moduledoc "Result of `BrasilInterface.Payroll.calculate_irpf/1`."
  @enforce_keys [
    :tax,
    :tax_before_reduction,
    :reduction,
    :taxable_base,
    :deduction_used,
    :used_simplified,
    :act
  ]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          tax: String.t(),
          tax_before_reduction: String.t(),
          reduction: String.t(),
          taxable_base: String.t(),
          deduction_used: String.t(),
          used_simplified: boolean(),
          act: String.t()
        }
end

defmodule BrasilInterface.Payroll.FgtsInput do
  @moduledoc "Input for `BrasilInterface.Payroll.calculate_fgts/1`."
  @enforce_keys [:gross_salary]
  defstruct [:gross_salary, :category]
  @type t :: %__MODULE__{gross_salary: String.t() | nil, category: String.t() | nil}
end

defmodule BrasilInterface.Payroll.FgtsResult do
  @moduledoc "Result of `BrasilInterface.Payroll.calculate_fgts/1`."
  @enforce_keys [:deposit, :rate, :act]
  defstruct [:deposit, :rate, :act]
  @type t :: %__MODULE__{deposit: String.t(), rate: String.t(), act: String.t()}
end

defmodule BrasilInterface.Payroll.SalaryInput do
  @moduledoc "Input for `BrasilInterface.Payroll.calculate_salary/1`."
  @enforce_keys [:gross_salary, :month]
  defstruct [:gross_salary, :month, :dependents, :alimony, :other_deductions, :fgts_category]

  @type t :: %__MODULE__{
          gross_salary: String.t() | nil,
          month: String.t() | nil,
          dependents: integer() | nil,
          alimony: String.t() | nil,
          other_deductions: String.t() | nil,
          fgts_category: String.t() | nil
        }
end

defmodule BrasilInterface.Payroll.SalaryResult do
  @moduledoc "Result of `BrasilInterface.Payroll.calculate_salary/1`."
  @enforce_keys [:gross_salary, :inss, :irpf, :net_salary, :fgts]
  defstruct [:gross_salary, :inss, :irpf, :net_salary, :fgts]

  @type t :: %__MODULE__{
          gross_salary: String.t(),
          inss: String.t(),
          irpf: String.t(),
          net_salary: String.t(),
          fgts: String.t()
        }
end

defmodule BrasilInterface.Payroll.Parse do
  @moduledoc false

  alias BrasilInterface.Error

  @spec bad_record(String.t()) :: {:error, Error.t()}
  def bad_record(id),
    do: {:error, Error.bad_argument(id, "fields", "payroll.R1", "fields must be a record")}

  @spec cents(String.t(), String.t(), term()) :: {:ok, non_neg_integer()} | {:error, Error.t()}
  def cents(fn_id, field, value) do
    if is_binary(value) and String.valid?(value) and
         Regex.match?(~r/\A(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?\z/, value) do
      {:ok, to_cents(value)}
    else
      msg = "#{field} must be a non-negative decimal with at most 2 decimal places"
      {:error, Error.bad_argument(fn_id, field, "payroll.R1", msg)}
    end
  end

  @spec optional_cents(String.t(), String.t(), term()) ::
          {:ok, non_neg_integer()} | {:error, Error.t()}
  def optional_cents(_fn_id, _field, nil), do: {:ok, 0}
  def optional_cents(fn_id, field, value), do: cents(fn_id, field, value)

  @spec to_cents(String.t()) :: non_neg_integer()
  def to_cents(value) do
    case String.split(value, ".") do
      [i] ->
        String.to_integer(i) * 100

      [i, f] ->
        padded = String.pad_trailing(f, 2, "0")
        String.to_integer(i) * 100 + String.to_integer(padded)
    end
  end

  @spec format_cents(non_neg_integer()) :: String.t()
  def format_cents(cents) do
    r = rem(cents, 100)
    s = Integer.to_string(r)
    "#{div(cents, 100)}.#{String.pad_leading(s, 2, "0")}"
  end

  @spec div_half_up(integer(), pos_integer()) :: integer()
  def div_half_up(num, den), do: div(num + div(den, 2), den)

  @spec month(String.t(), term()) :: {:ok, String.t()} | {:error, Error.t()}
  def month(fn_id, value) do
    if is_binary(value) and String.valid?(value) and
         Regex.match?(~r/\A[0-9]{4}-(0[1-9]|1[0-2])\z/, value) do
      {:ok, value}
    else
      {:error,
       Error.bad_argument(fn_id, "month", "payroll.R2", "month must be in YYYY-MM format")}
    end
  end

  @spec dependents(String.t(), term()) :: {:ok, non_neg_integer()} | {:error, Error.t()}
  def dependents(_fn_id, nil), do: {:ok, 0}
  def dependents(_fn_id, dep) when is_integer(dep) and dep >= 0, do: {:ok, dep}

  def dependents(fn_id, _dep) do
    msg = "dependents must be a non-negative integer"
    {:error, Error.bad_argument(fn_id, "dependents", "payroll.R5", msg)}
  end

  @spec find_table(String.t(), [map()], String.t(), String.t()) ::
          {:ok, map()} | {:error, Error.t()}
  def find_table(fn_id, tables, label, m) do
    case Enum.find(tables, &(m >= &1.valid_from and m <= &1.valid_until)) do
      nil -> {:error, Error.new(:out_of_range, fn_id, "no #{label} table for #{m}", "payroll.R3")}
      table -> {:ok, table}
    end
  end
end

defmodule BrasilInterface.Payroll.Tax do
  @moduledoc false

  alias BrasilInterface.Payroll.InssInput
  alias BrasilInterface.Payroll.InssResult
  alias BrasilInterface.Payroll.IrpfInput
  alias BrasilInterface.Payroll.IrpfResult
  alias BrasilInterface.Payroll.Parse

  @inss_tables [
    %{
      valid_from: "2026-01",
      valid_until: "2026-12",
      act: "Portaria Interministerial MPS/MF nº 13/2026",
      ceiling: 847_555,
      brackets: [
        {0, 162_100, 750},
        {162_100, 290_284, 900},
        {290_284, 435_427, 1_200},
        {435_427, 847_555, 1_400}
      ]
    }
  ]

  @irpf_tables [
    %{
      valid_from: "2026-01",
      valid_until: "2026-12",
      act: "Lei nº 15.191/2025; Lei nº 15.270/2025",
      dependent_deduction: 18_959,
      simplified_discount: 60_720,
      brackets: [
        {242_880, 0, 0},
        {282_665, 750, 18_216},
        {375_105, 1_500, 39_416},
        {466_468, 2_250, 67_549},
        {nil, 2_750, 90_873}
      ],
      reduction_zero_up_to: 500_000,
      reduction_max: 31_289,
      reduction_fade_up_to: 735_000,
      reduction_intercept: 97_862,
      reduction_slope_num: 133_145,
      reduction_slope_den: 1_000_000
    }
  ]

  @spec inss(term(), String.t()) :: {:ok, InssResult.t()} | {:error, BrasilInterface.Error.t()}
  def inss(input, fn_id \\ "payroll.calculateInss")

  def inss(%InssInput{} = input, fn_id) do
    with {:ok, gross} <- Parse.cents(fn_id, "grossSalary", input.gross_salary),
         {:ok, ref_month} <- Parse.month(fn_id, input.month),
         {:ok, table} <- Parse.find_table(fn_id, @inss_tables, "INSS", ref_month) do
      {:ok, build_inss(gross, table)}
    end
  end

  def inss(_other, fn_id), do: Parse.bad_record(fn_id)

  @spec irpf(term(), String.t()) :: {:ok, IrpfResult.t()} | {:error, BrasilInterface.Error.t()}
  def irpf(input, fn_id \\ "payroll.calculateIrpf")

  def irpf(%IrpfInput{} = input, fn_id) do
    with {:ok, gross} <- Parse.cents(fn_id, "grossSalary", input.gross_salary),
         {:ok, ref_month} <- Parse.month(fn_id, input.month),
         {:ok, given} <- parse_deductions(fn_id, input.inss, input),
         {:ok, deductions} <- resolve_inss(fn_id, gross, ref_month, given),
         {:ok, table} <- Parse.find_table(fn_id, @irpf_tables, "IRPF", ref_month) do
      {:ok, build_irpf(gross, deductions, table)}
    end
  end

  def irpf(_other, fn_id), do: Parse.bad_record(fn_id)

  defp build_inss(gross, table) do
    {contribution, base} = compute_inss_cents(gross, table)
    effective_rate = if gross == 0, do: 0, else: Parse.div_half_up(contribution * 10_000, gross)

    %InssResult{
      contribution: Parse.format_cents(contribution),
      contribution_base: Parse.format_cents(base),
      ceiling: Parse.format_cents(table.ceiling),
      effective_rate: Parse.format_cents(effective_rate),
      act: table.act
    }
  end

  # The deductions, checked in the order of the fields.
  @spec parse_deductions(String.t(), term(), map()) ::
          {:ok,
           {non_neg_integer() | nil, non_neg_integer(), non_neg_integer(), non_neg_integer()}}
          | {:error, BrasilInterface.Error.t()}
  def parse_deductions(fn_id, inss, input) do
    with {:ok, inss_arg} <- validate_inss(fn_id, inss),
         {:ok, dependents} <- Parse.dependents(fn_id, input.dependents),
         {:ok, alimony} <- Parse.optional_cents(fn_id, "alimony", input.alimony),
         {:ok, other} <- Parse.optional_cents(fn_id, "otherDeductions", input.other_deductions) do
      {:ok, {inss_arg, dependents, alimony, other}}
    end
  end

  defp validate_inss(_fn_id, nil), do: {:ok, nil}
  defp validate_inss(fn_id, value), do: Parse.cents(fn_id, "inss", value)

  defp resolve_inss(fn_id, gross, ref_month, {nil, dependents, alimony, other}) do
    with {:ok, table} <- Parse.find_table(fn_id, @inss_tables, "INSS", ref_month) do
      {contribution, _base} = compute_inss_cents(gross, table)
      {:ok, {contribution, dependents, alimony, other}}
    end
  end

  defp resolve_inss(_fn_id, _gross, _ref_month, deductions), do: {:ok, deductions}

  defp compute_inss_cents(gross_cents, table) do
    base = min(gross_cents, table.ceiling)

    total =
      Enum.reduce(table.brackets, 0, fn {lo, hi, rate_bps}, acc ->
        if base > lo, do: acc + div((min(base, hi) - lo) * rate_bps, 10_000), else: acc
      end)

    {total, base}
  end

  defp build_irpf(gross, {inss_cents, dependents, alimony, other}, table) do
    legal = inss_cents + dependents * table.dependent_deduction + alimony + other
    used_simplified = table.simplified_discount > legal
    deduction_used = if used_simplified, do: table.simplified_discount, else: legal
    taxable_base = max(gross - deduction_used, 0)
    tax_before = irpf_base_tax(taxable_base, table.brackets)
    reduction = irpf_reduction(gross, tax_before, table)

    %IrpfResult{
      tax: Parse.format_cents(tax_before - reduction),
      tax_before_reduction: Parse.format_cents(tax_before),
      reduction: Parse.format_cents(reduction),
      taxable_base: Parse.format_cents(taxable_base),
      deduction_used: Parse.format_cents(deduction_used),
      used_simplified: used_simplified,
      act: table.act
    }
  end

  defp irpf_base_tax(taxable_base, brackets) do
    {_up_to, rate_bps, parcel} =
      Enum.find(brackets, fn {up_to, _r, _p} -> is_nil(up_to) or taxable_base <= up_to end)

    max(Parse.div_half_up(taxable_base * rate_bps, 10_000) - parcel, 0)
  end

  defp irpf_reduction(gross, tax_before, table) do
    cond do
      gross <= table.reduction_zero_up_to -> min(tax_before, table.reduction_max)
      gross <= table.reduction_fade_up_to -> fade_reduction(gross, tax_before, table)
      true -> 0
    end
  end

  defp fade_reduction(gross, tax_before, table) do
    intercept_num = table.reduction_intercept * table.reduction_slope_den
    diff = max(intercept_num - gross * table.reduction_slope_num, 0)
    min(tax_before, Parse.div_half_up(diff, table.reduction_slope_den))
  end
end

defmodule BrasilInterface.Payroll.Comp do
  @moduledoc false

  alias BrasilInterface.Error
  alias BrasilInterface.Payroll.FgtsInput
  alias BrasilInterface.Payroll.FgtsResult
  alias BrasilInterface.Payroll.InssInput
  alias BrasilInterface.Payroll.IrpfInput
  alias BrasilInterface.Payroll.Parse
  alias BrasilInterface.Payroll.SalaryInput
  alias BrasilInterface.Payroll.SalaryResult
  alias BrasilInterface.Payroll.Tax

  @fgts_act "Lei nº 8.036/1990, art. 15"

  defdelegate inss(input), to: Tax
  defdelegate irpf(input), to: Tax

  @spec fgts(term()) :: {:ok, FgtsResult.t()} | {:error, Error.t()}
  def fgts(%FgtsInput{} = input) do
    with {:ok, gross} <- Parse.cents("payroll.calculateFgts", "grossSalary", input.gross_salary),
         {:ok, rate_pct} <- fgts_rate("payroll.calculateFgts", input.category, "category") do
      deposit = div(gross * rate_pct, 100)

      {:ok,
       %FgtsResult{
         deposit: Parse.format_cents(deposit),
         rate: Parse.format_cents(rate_pct * 100),
         act: @fgts_act
       }}
    end
  end

  def fgts(_other), do: Parse.bad_record("payroll.calculateFgts")

  @spec salary(term()) :: {:ok, SalaryResult.t()} | {:error, Error.t()}
  def salary(%SalaryInput{} = input) do
    with {:ok, gross} <-
           Parse.cents("payroll.calculateSalary", "grossSalary", input.gross_salary),
         {:ok, ref_month} <- Parse.month("payroll.calculateSalary", input.month) do
      build_salary("payroll.calculateSalary", gross, ref_month, input)
    end
  end

  def salary(_other), do: Parse.bad_record("payroll.calculateSalary")

  defp build_salary(fn_id, gross, ref_month, input) do
    gross_str = Parse.format_cents(gross)

    with {:ok, _checked} <- Tax.parse_deductions(fn_id, nil, input),
         {:ok, rate_pct} <- fgts_rate(fn_id, input.fgts_category, "fgtsCategory"),
         {:ok, inss_res} <-
           Tax.inss(%InssInput{gross_salary: gross_str, month: ref_month}, fn_id),
         irpf_in = to_irpf_input(gross_str, ref_month, inss_res.contribution, input),
         {:ok, irpf_res} <- Tax.irpf(irpf_in, fn_id) do
      net_cents = gross - Parse.to_cents(inss_res.contribution) - Parse.to_cents(irpf_res.tax)
      fgts_cents = div(gross * rate_pct, 100)

      {:ok,
       %SalaryResult{
         gross_salary: gross_str,
         inss: inss_res.contribution,
         irpf: irpf_res.tax,
         net_salary: Parse.format_cents(net_cents),
         fgts: Parse.format_cents(fgts_cents)
       }}
    end
  end

  defp to_irpf_input(gross_str, ref_month, inss_str, input) do
    %IrpfInput{
      gross_salary: gross_str,
      month: ref_month,
      inss: inss_str,
      dependents: input.dependents,
      alimony: input.alimony,
      other_deductions: input.other_deductions
    }
  end

  defp fgts_rate(_fn_id, nil, _field), do: {:ok, 8}
  defp fgts_rate(_fn_id, "standard", _field), do: {:ok, 8}
  defp fgts_rate(_fn_id, "apprentice", _field), do: {:ok, 2}

  defp fgts_rate(fn_id, _other, field) do
    msg = "category must be 'standard' or 'apprentice'"
    {:error, Error.bad_argument(fn_id, field, "payroll.R6", msg)}
  end
end

defmodule BrasilInterface.Payroll do
  @moduledoc "Monthly Brazilian payroll calculations (payroll.R1 to R7): INSS, IRRF, FGTS and net salary."

  alias BrasilInterface.Error
  alias BrasilInterface.Payroll.Comp
  alias BrasilInterface.Payroll.FgtsInput
  alias BrasilInterface.Payroll.FgtsResult
  alias BrasilInterface.Payroll.InssInput
  alias BrasilInterface.Payroll.InssResult
  alias BrasilInterface.Payroll.IrpfInput
  alias BrasilInterface.Payroll.IrpfResult
  alias BrasilInterface.Payroll.SalaryInput
  alias BrasilInterface.Payroll.SalaryResult

  @doc "Computes the progressive employee INSS contribution for a reference month (payroll.R1 to R4)."
  @spec calculate_inss(term()) :: {:ok, InssResult.t()} | {:error, Error.t()}
  def calculate_inss(input), do: Comp.inss(input)

  @doc "Like `calculate_inss/1`, raising on error."
  @spec calculate_inss!(InssInput.t()) :: InssResult.t()
  def calculate_inss!(input) do
    res = calculate_inss(input)
    Error.unwrap!(res)
  end

  @doc "Computes monthly withheld IRRF income tax, including automatic simplified discount and Lei nº 15.270/2025 reduction (payroll.R1 to R5)."
  @spec calculate_irpf(term()) :: {:ok, IrpfResult.t()} | {:error, Error.t()}
  def calculate_irpf(input), do: Comp.irpf(input)

  @doc "Like `calculate_irpf/1`, raising on error."
  @spec calculate_irpf!(IrpfInput.t()) :: IrpfResult.t()
  def calculate_irpf!(input) do
    res = calculate_irpf(input)
    Error.unwrap!(res)
  end

  @doc "Computes the monthly employer FGTS deposit: 8% standard or 2% apprentice (payroll.R1, R6)."
  @spec calculate_fgts(term()) :: {:ok, FgtsResult.t()} | {:error, Error.t()}
  def calculate_fgts(input), do: Comp.fgts(input)

  @doc "Like `calculate_fgts/1`, raising on error."
  @spec calculate_fgts!(FgtsInput.t()) :: FgtsResult.t()
  def calculate_fgts!(input) do
    res = calculate_fgts(input)
    Error.unwrap!(res)
  end

  @doc "Computes INSS, IRRF, net salary, and employer FGTS deposit for a monthly salary (payroll.R1 to R7)."
  @spec calculate_salary(term()) :: {:ok, SalaryResult.t()} | {:error, Error.t()}
  def calculate_salary(input), do: Comp.salary(input)

  @doc "Like `calculate_salary/1`, raising on error."
  @spec calculate_salary!(SalaryInput.t()) :: SalaryResult.t()
  def calculate_salary!(input) do
    res = calculate_salary(input)
    Error.unwrap!(res)
  end
end
