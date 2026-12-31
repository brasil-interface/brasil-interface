# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Termination do
  @moduledoc """
  Itemized CLT termination pay calculation aid (termination.R1 to R7).

  Calculation aid only, not legal advice. Does not cover collective bargaining agreements,
  court orders, job tenure protections, variable pay averages, or tax withholdings.
  """

  alias BrasilInterface.Error
  alias BrasilInterface.IsoDate

  defmodule Input do
    @moduledoc "Input fields for `termination.calculate`."
    @enforce_keys [
      :gross_salary,
      :admission_date,
      :termination_date,
      :termination_type,
      :notice_mode
    ]
    defstruct [
      :gross_salary,
      :admission_date,
      :termination_date,
      :termination_type,
      :notice_mode,
      :expired_vacation_periods,
      :fgts_balance
    ]

    @type t :: %__MODULE__{
            gross_salary: String.t() | nil,
            admission_date: String.t() | nil,
            termination_date: String.t() | nil,
            termination_type: String.t() | nil,
            notice_mode: String.t() | nil,
            expired_vacation_periods: non_neg_integer() | nil,
            fgts_balance: String.t() | nil
          }
  end

  defmodule Result do
    @moduledoc "Itemized result of `termination.calculate` (calculation aid only, not legal advice)."
    @enforce_keys [
      :salary_balance,
      :notice_days,
      :notice_pay,
      :thirteenth_proportional,
      :proportional_vacation,
      :proportional_vacation_third,
      :expired_vacation,
      :expired_vacation_third,
      :total_gross,
      :fgts_fine
    ]
    defstruct [
      :salary_balance,
      :notice_days,
      :notice_pay,
      :thirteenth_proportional,
      :proportional_vacation,
      :proportional_vacation_third,
      :expired_vacation,
      :expired_vacation_third,
      :total_gross,
      :fgts_fine
    ]

    @type t :: %__MODULE__{
            salary_balance: String.t(),
            notice_days: non_neg_integer(),
            notice_pay: String.t(),
            thirteenth_proportional: String.t(),
            proportional_vacation: String.t(),
            proportional_vacation_third: String.t(),
            expired_vacation: String.t(),
            expired_vacation_third: String.t(),
            total_gross: String.t(),
            fgts_fine: String.t()
          }
  end

  @fn_name "termination.calculate"
  @termination_types [
    "dismissal_without_cause",
    "dismissal_for_cause",
    "resignation",
    "mutual_agreement"
  ]
  @notice_modes ["worked", "indemnified", "waived"]

  @doc "Computes itemized CLT termination pay components (termination.R1 to R7)."
  @spec calculate(term()) :: {:ok, Result.t()} | {:error, Error.t()}
  def calculate(%Input{} = fields) do
    with {:ok, input} <- parse_input(fields) do
      {:ok, compute(input)}
    end
  end

  def calculate(_other) do
    {:error, Error.bad_argument(@fn_name, "fields", "termination.R1", "fields must be a record")}
  end

  @doc "Like `calculate/1`, raising on error."
  @spec calculate!(Input.t()) :: Result.t()
  def calculate!(fields) do
    fields
    |> calculate()
    |> Error.unwrap!()
  end

  defp parse_input(fields) do
    with {:ok, core} <- parse_core(fields),
         {:ok, extras} <- parse_extras(fields) do
      {:ok, Map.merge(core, extras)}
    end
  end

  defp parse_core(fields) do
    with {:ok, gross} <- parse_cents("grossSalary", fields.gross_salary),
         {:ok, adm} <- parse_date("admissionDate", fields.admission_date),
         {:ok, term} <- parse_date("terminationDate", fields.termination_date),
         :ok <- check_order(adm, term) do
      {:ok, %{gross: gross, adm: adm, term: term}}
    end
  end

  defp parse_extras(fields) do
    with {:ok, ttype} <-
           check_enum("terminationType", fields.termination_type, @termination_types),
         {:ok, mode} <- check_enum("noticeMode", fields.notice_mode, @notice_modes),
         {:ok, exp_periods} <-
           parse_non_neg_int("expiredVacationPeriods", fields.expired_vacation_periods),
         {:ok, fgts} <- parse_optional_cents("fgtsBalance", fields.fgts_balance) do
      {:ok, %{ttype: ttype, mode: mode, exp_periods: exp_periods, fgts: fgts}}
    end
  end

  defp parse_date(field, value) do
    case IsoDate.parse_day(value) do
      nil ->
        {:error,
         Error.bad_argument(
           @fn_name,
           field,
           "termination.R1",
           "#{field} must be a valid ISO date YYYY-MM-DD"
         )}

      day ->
        {:ok, IsoDate.from_day(day)}
    end
  end

  defp check_order(adm, term) do
    if Date.compare(term, adm) == :lt do
      {:error,
       Error.bad_argument(
         @fn_name,
         "terminationDate",
         "termination.R1",
         "terminationDate must be on or after admissionDate"
       )}
    else
      :ok
    end
  end

  defp check_enum(field, value, allowed) do
    if is_binary(value) and value in allowed do
      {:ok, value}
    else
      {:error, Error.bad_argument(@fn_name, field, "termination.R2", "invalid #{field}")}
    end
  end

  defp parse_non_neg_int(_field, nil), do: {:ok, 0}

  defp parse_non_neg_int(_field, value) when is_integer(value) and value >= 0, do: {:ok, value}

  defp parse_non_neg_int(field, _value) do
    {:error,
     Error.bad_argument(
       @fn_name,
       field,
       "termination.R1",
       "#{field} must be a non-negative integer"
     )}
  end

  defp parse_optional_cents(_field, nil), do: {:ok, 0}
  defp parse_optional_cents(field, value), do: parse_cents(field, value)

  defp parse_cents(field, value) when is_binary(value) do
    if Regex.match?(~r/\A(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?\z/, value) do
      {:ok, to_cents(value)}
    else
      bad_decimal(field)
    end
  end

  defp parse_cents(field, _value), do: bad_decimal(field)

  defp bad_decimal(field) do
    {:error,
     Error.bad_argument(
       @fn_name,
       field,
       "termination.R1",
       "#{field} must be a non-negative decimal with at most 2 decimal places"
     )}
  end

  defp to_cents(value) do
    case String.split(value, ".") do
      [int_part] ->
        String.to_integer(int_part) * 100

      [int_part, frac_part] ->
        padded = String.pad_trailing(frac_part, 2, "0")
        String.to_integer(int_part) * 100 + String.to_integer(padded)
    end
  end

  defp format_cents(cents) do
    int_part = div(cents, 100)

    frac_part =
      cents
      |> rem(100)
      |> Integer.to_string()
      |> String.pad_leading(2, "0")

    "#{int_part}.#{frac_part}"
  end

  defp div_half_up(num, den), do: div(num + div(den, 2), den)

  defp compute(input) do
    %{gross: gross, adm: adm, term: term, ttype: ttype, mode: mode} = input

    salary_balance = salary_balance(gross, adm, term)
    notice_days = compute_notice_days(ttype, completed_years(adm, term))
    {notice_pay, eff_end} = compute_notice_pay(gross, term, ttype, mode, notice_days)
    {thirteenth, prop_vac} = compute_proportional(gross, adm, term, eff_end, ttype)
    exp_vac = gross * input.exp_periods
    fgts_fine = compute_fgts_fine(input.fgts, ttype)

    build_result(%{
      salary_balance: salary_balance,
      notice_days: notice_days,
      notice_pay: notice_pay,
      thirteenth: thirteenth,
      prop_vac: prop_vac,
      exp_vac: exp_vac,
      fgts_fine: fgts_fine
    })
  end

  defp build_result(parts) do
    prop_vac_third = div_half_up(parts.prop_vac, 3)
    exp_vac_third = div_half_up(parts.exp_vac, 3)

    total_gross =
      parts.salary_balance + parts.notice_pay + parts.thirteenth + parts.prop_vac +
        prop_vac_third + parts.exp_vac + exp_vac_third

    %Result{
      salary_balance: format_cents(parts.salary_balance),
      notice_days: parts.notice_days,
      notice_pay: format_cents(parts.notice_pay),
      thirteenth_proportional: format_cents(parts.thirteenth),
      proportional_vacation: format_cents(parts.prop_vac),
      proportional_vacation_third: format_cents(prop_vac_third),
      expired_vacation: format_cents(parts.exp_vac),
      expired_vacation_third: format_cents(exp_vac_third),
      total_gross: format_cents(total_gross),
      fgts_fine: format_cents(parts.fgts_fine)
    }
  end

  defp salary_balance(gross, adm, term) do
    same_month = adm.year == term.year and adm.month == term.month
    last_day = days_in_month(term.year, term.month)

    days =
      cond do
        term.day == last_day and (not same_month or adm.day == 1) -> 30
        same_month -> min(term.day - adm.day + 1, 30)
        true -> min(term.day, 30)
      end

    div_half_up(gross * days, 30)
  end

  defp compute_notice_days(ttype, yrs)
       when ttype in ["dismissal_without_cause", "mutual_agreement"],
       do: min(90, 30 + 3 * yrs)

  defp compute_notice_days("resignation", _yrs), do: 30
  defp compute_notice_days("dismissal_for_cause", _yrs), do: 0

  defp compute_notice_pay(gross, term, "dismissal_without_cause", "indemnified", notice_days),
    do: {div_half_up(gross * notice_days, 30), Date.add(term, notice_days)}

  defp compute_notice_pay(gross, term, "mutual_agreement", "indemnified", notice_days),
    do: {div_half_up(gross * notice_days, 60), Date.add(term, notice_days)}

  defp compute_notice_pay(_gross, term, _ttype, _mode, _notice_days), do: {0, term}

  defp compute_proportional(_gross, _adm, _term, _eff_end, "dismissal_for_cause"), do: {0, 0}

  defp compute_proportional(gross, adm, term, eff_end, _ttype) do
    avos13 = count_avos_13(adm, term, eff_end)
    avos_vac = count_avos_vacation(adm, term, eff_end)
    {div_half_up(gross * avos13, 12), div_half_up(gross * avos_vac, 12)}
  end

  defp count_avos_13(adm, term, eff_end) do
    jan1 = Date.new!(term.year, 1, 1)
    start13 = if Date.compare(adm, jan1) == :gt, do: adm, else: jan1
    first_month = start13.year * 12 + (start13.month - 1)
    last_month = eff_end.year * 12 + (eff_end.month - 1)

    Enum.count(first_month..last_month, fn ym ->
      year = div(ym, 12)
      month = rem(ym, 12) + 1
      m_start = if ym == first_month, do: start13, else: Date.new!(year, month, 1)

      m_end =
        if ym == last_month,
          do: eff_end,
          else: end_of_month(year, month)

      Date.diff(m_end, m_start) + 1 >= 15
    end)
  end

  defp count_avos_vacation(adm, term, eff_end) do
    years_term = completed_years(adm, term)
    years_eff = completed_years(adm, eff_end)
    anniv = add_years_clamped(adm, years_eff)
    raw_months = (eff_end.year - anniv.year) * 12 + (eff_end.month - anniv.month)
    months = if eff_end.day < anniv.day, do: raw_months - 1, else: raw_months
    total_months = anniv.month - 1 + months
    ny = anniv.year + div(total_months, 12)
    nm = rem(total_months, 12) + 1
    nd = min(anniv.day, days_in_month(ny, nm))
    rem_days = Date.diff(eff_end, Date.new!(ny, nm, nd)) + 1
    frac = if rem_days >= 15, do: 1, else: 0
    (years_eff - years_term) * 12 + months + frac
  end

  defp end_of_month(year, month) do
    year
    |> Date.new!(month, 1)
    |> Date.end_of_month()
  end

  defp completed_years(adm, end_date) do
    raw = end_date.year - adm.year
    years = if {end_date.month, end_date.day} < {adm.month, adm.day}, do: raw - 1, else: raw
    max(years, 0)
  end

  defp add_years_clamped(date, years) do
    year = date.year + years
    day = min(date.day, days_in_month(year, date.month))
    Date.new!(year, date.month, day)
  end

  defp days_in_month(year, month) do
    year
    |> Date.new!(month, 1)
    |> Date.days_in_month()
  end

  defp compute_fgts_fine(fgts, "dismissal_without_cause"), do: div_half_up(fgts * 40, 100)
  defp compute_fgts_fine(fgts, "mutual_agreement"), do: div_half_up(fgts * 20, 100)
  defp compute_fgts_fine(_fgts, _ttype), do: 0
end
