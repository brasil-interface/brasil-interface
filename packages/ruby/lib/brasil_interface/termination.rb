# frozen_string_literal: true

require "date"

module BrasilInterface
  # Termination pay: itemized CLT calculation aid for four settled contract endings (termination.R1 to R7).
  # Not legal advice.
  module Termination
    # Input fields for `calculate`. Absent and null optional fields are nil.
    class TerminationInput < Data.define(
      :gross_salary,
      :admission_date,
      :termination_date,
      :termination_type,
      :notice_mode,
      :expired_vacation_periods,
      :fgts_balance
    )
      def initialize(
        gross_salary:,
        admission_date:,
        termination_date:,
        termination_type:,
        notice_mode:,
        expired_vacation_periods: nil,
        fgts_balance: nil
      )
        super
      end
    end

    # Itemized result of `calculate`.
    TerminationResult = Data.define(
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
    )

    FN = "termination.calculate"
    DECIMAL_RE = /\A(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?\z/
    TERMINATION_TYPES = %w[dismissal_without_cause dismissal_for_cause resignation mutual_agreement].freeze
    NOTICE_MODES = %w[worked indemnified waived].freeze

    module_function

    # Computes itemized CLT termination pay components (calculation aid only, not legal advice).
    def calculate(fields)
      raise Error.bad_argument(FN, "fields", "termination.R1", "fields must be a record") unless fields.is_a?(TerminationInput)

      gross = parse_cents("grossSalary", fields.gross_salary)
      adm_jd = parse_date("admissionDate", fields.admission_date)
      term_jd = parse_date("terminationDate", fields.termination_date)
      raise Error.bad_argument(FN, "terminationDate", "termination.R1", "terminationDate must be on or after admissionDate") if term_jd < adm_jd

      ttype = check_enum("terminationType", fields.termination_type, TERMINATION_TYPES)
      notice_mode = check_enum("noticeMode", fields.notice_mode, NOTICE_MODES)
      exp_vac_periods = parse_periods(fields.expired_vacation_periods)
      fgts_balance = fields.fgts_balance.nil? ? 0 : parse_cents("fgtsBalance", fields.fgts_balance)

      adm = Date.jd(adm_jd, Date::GREGORIAN)
      term = Date.jd(term_jd, Date::GREGORIAN)
      same_month = adm.year == term.year && adm.month == term.month
      full_month = term.day == Date.new(term.year, term.month, -1, Date::GREGORIAN).day && (!same_month || adm.day == 1)
      days_worked = if full_month
        30
      elsif same_month
        [term.day - adm.day + 1, 30].min
      else
        [term.day, 30].min
      end
      salary_balance = div_half_up(gross * days_worked, 30)

      notice_days, notice_pay, eff_end = compute_notice(ttype, notice_mode, gross, adm, term)
      thirteenth, prop_vac = compute_accruals(ttype, gross, adm, term, eff_end)
      prop_vac_third = div_half_up(prop_vac, 3)
      exp_vac = gross * exp_vac_periods
      exp_vac_third = div_half_up(exp_vac, 3)
      total_gross = salary_balance + notice_pay + thirteenth + prop_vac + prop_vac_third + exp_vac + exp_vac_third
      fgts_fine = compute_fgts_fine(ttype, fgts_balance)

      TerminationResult.new(
        salary_balance: format_cents(salary_balance),
        notice_days:,
        notice_pay: format_cents(notice_pay),
        thirteenth_proportional: format_cents(thirteenth),
        proportional_vacation: format_cents(prop_vac),
        proportional_vacation_third: format_cents(prop_vac_third),
        expired_vacation: format_cents(exp_vac),
        expired_vacation_third: format_cents(exp_vac_third),
        total_gross: format_cents(total_gross),
        fgts_fine: format_cents(fgts_fine)
      )
    end

    def parse_cents(field, value)
      text = Normalise.text(value)
      unless text && DECIMAL_RE.match?(text)
        raise Error.bad_argument(FN, field, "termination.R1", "#{field} must be a non-negative decimal with at most 2 decimal places")
      end

      int_part, frac_part = text.split(".")
      int_part.to_i * 100 + frac_part.to_s.ljust(2, "0").to_i
    end

    def parse_date(field, value)
      IsoDate.parse_day(value) || raise(Error.bad_argument(FN, field, "termination.R1", "#{field} must be a valid ISO date YYYY-MM-DD"))
    end

    def check_enum(field, value, allowed)
      text = Normalise.text(value)
      return text if text && allowed.include?(text)

      raise Error.bad_argument(FN, field, "termination.R2", "invalid #{field}")
    end

    def parse_periods(value)
      return 0 if value.nil?
      return value if value.is_a?(Integer) && value >= 0

      raise Error.bad_argument(FN, "expiredVacationPeriods", "termination.R1", "expiredVacationPeriods must be a non-negative integer")
    end

    def div_half_up(num, den)
      (num + den / 2) / den
    end

    def format_cents(cents)
      "#{cents / 100}.#{(cents % 100).to_s.rjust(2, "0")}"
    end

    def completed_years(adm, finish)
      y = finish.year - adm.year
      y -= 1 if finish.month < adm.month || (finish.month == adm.month && finish.day < adm.day)
      [y, 0].max
    end

    def add_years_clamped(dt, years)
      y = dt.year + years
      max_d = Date.new(y, dt.month, -1, Date::GREGORIAN).day
      Date.new(y, dt.month, [dt.day, max_d].min, Date::GREGORIAN)
    end

    def compute_notice(ttype, notice_mode, gross, adm, term)
      notice_days = case ttype
      when "dismissal_without_cause", "mutual_agreement" then [90, 30 + 3 * completed_years(adm, term)].min
      when "resignation" then 30
      else 0
      end

      return [notice_days, 0, term] unless notice_mode == "indemnified"

      case ttype
      when "dismissal_without_cause" then [notice_days, div_half_up(gross * notice_days, 30), Date.jd(term.jd + notice_days, Date::GREGORIAN)]
      when "mutual_agreement" then [notice_days, div_half_up(gross * notice_days, 60), Date.jd(term.jd + notice_days, Date::GREGORIAN)]
      else [notice_days, 0, term]
      end
    end

    def compute_accruals(ttype, gross, adm, term, eff_end)
      return [0, 0] if ttype == "dismissal_for_cause"

      [div_half_up(gross * avos_13(adm, term, eff_end), 12), div_half_up(gross * avos_vac(adm, term, eff_end), 12)]
    end

    def avos_13(adm, term, eff_end)
      jan1 = Date.new(term.year, 1, 1, Date::GREGORIAN)
      start13 = (adm > jan1) ? adm : jan1
      start_ym = start13.year * 12 + start13.month - 1
      end_ym = eff_end.year * 12 + eff_end.month - 1
      (start_ym..end_ym).count do |ym|
        y = ym / 12
        m = ym % 12 + 1
        m_start = (ym == start_ym) ? start13 : Date.new(y, m, 1, Date::GREGORIAN)
        m_end = (ym == end_ym) ? eff_end : Date.new(y, m, -1, Date::GREGORIAN)
        (m_end.jd - m_start.jd + 1) >= 15
      end
    end

    def avos_vac(adm, term, eff_end)
      end_years = completed_years(adm, eff_end)
      extra_years = end_years - completed_years(adm, term)
      anniv = add_years_clamped(adm, end_years)
      months = (eff_end.year - anniv.year) * 12 + (eff_end.month - anniv.month)
      months -= 1 if eff_end.day < anniv.day
      total_months = anniv.month - 1 + months
      ny = anniv.year + total_months / 12
      nm = total_months % 12 + 1
      nd = [anniv.day, Date.new(ny, nm, -1, Date::GREGORIAN).day].min
      rem_days = eff_end.jd - Date.new(ny, nm, nd, Date::GREGORIAN).jd + 1
      extra_years * 12 + months + ((rem_days >= 15) ? 1 : 0)
    end

    def compute_fgts_fine(ttype, fgts_balance)
      case ttype
      when "dismissal_without_cause" then div_half_up(fgts_balance * 40, 100)
      when "mutual_agreement" then div_half_up(fgts_balance * 20, 100)
      else 0
      end
    end

    private_class_method :parse_cents, :parse_date, :check_enum, :parse_periods, :div_half_up, :format_cents,
      :completed_years, :add_years_clamped, :compute_notice, :compute_accruals, :avos_13, :avos_vac, :compute_fgts_fine
    private_constant :FN, :DECIMAL_RE, :TERMINATION_TYPES, :NOTICE_MODES
  end
end
