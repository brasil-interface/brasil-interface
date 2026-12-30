# frozen_string_literal: true

module BrasilInterface
  # Legal deadlines: the day a deadline in days falls due (legalDeadline.R1 to R14).
  module LegalDeadline
    module_function

    # Return the due day of a deadline in business days, under the CPC and the CLT (legalDeadline.R7). The start day `date`
    # is not counted, and 20 December to 20 January suspends the count. `closed_days` lists the days without court hours that
    # federal and state law do not set: municipal holidays, optional days off, suspensions. Pass [] for none.
    # Raises invalid_input for a bad date, invalid_argument for bad days, closed_days or options, unsupported for a UF whose
    # holidays are on hold, and out_of_range past 9999-12-31.
    def get_civil_due_date(date, days, closed_days, uf: nil, federal_court: nil)
      fn = "legalDeadline.getCivilDueDate"
      calendar = court_calendar(fn, uf, Options.check_bool(fn, "federalCourt", federal_court))
      start, closed = read(fn, date, days, closed_days)
      open = ->(day) { outside_recess?(day) && calendar.call(day) && !closed.include?(day) }
      IsoDate.iso_date(nth(fn, start, days, open))
    end

    # Return the due day of a deadline in calendar days, under the CPP (legalDeadline.R8, R10, R11). It starts on the first day
    # with court hours after `date`, and a due day without court hours moves to the next one that has them. 20 December to
    # 20 January suspends the count. `closed_days` and the errors are those of {get_civil_due_date}.
    def get_criminal_due_date(date, days, closed_days, uf: nil, federal_court: nil)
      criminal_due_date("legalDeadline.getCriminalDueDate", date, days, closed_days, true, uf:, federal_court:)
    end

    # Return the due day of an urgent criminal deadline, under CPP art. 798-A: a defendant in custody, Lei Maria da Penha and
    # urgent measures (legalDeadline.R8). It is the count of {get_criminal_due_date} with no suspension from 20 December to
    # 20 January. `closed_days` and the errors are those of {get_civil_due_date}.
    def get_urgent_criminal_due_date(date, days, closed_days, uf: nil, federal_court: nil)
      criminal_due_date("legalDeadline.getUrgentCriminalDueDate", date, days, closed_days, false, uf:, federal_court:)
    end

    # Return the due day of a deadline in calendar days, under Lei 9.784/1999, the federal administrative procedure
    # (legalDeadline.R12). Nothing suspends it, and a due day that is not a business day moves to the next one.
    # `closed_days` and the errors are those of {get_civil_due_date}.
    def get_administrative_due_date(date, days, closed_days, uf: nil)
      fn = "legalDeadline.getAdministrativeDueDate"
      business = Calendar.business_days(Calendar.rows_for(fn, uf, "legalDeadline.R9"))
      start, closed = read(fn, date, days, closed_days)
      last = nth(fn, start, days, ->(_day) { true })
      IsoDate.iso_date(nth(fn, last - 1, 1, ->(day) { business.call(day) && !closed.include?(day) }))
    end

    # The court business days of the options (R5, R6, R9), before `closed_days`: a business day of the scope that is not a
    # court holiday of its year.
    def court_calendar(fn, uf, federal)
      business = Calendar.business_days(Calendar.rows_for(fn, uf, "legalDeadline.R9"))
      years = {} #: Hash[Integer, Array[String]]
      lambda do |day|
        next false unless business.call(day)

        year = Date.jd(day, Date::GREGORIAN).year
        years[year] ||= court_holidays(year, federal)
        !years[year].include?(IsoDate.iso_date(day))
      end
    end

    # The days of a year that close every court (R5) and, with `federal`, the federal and superior courts (R6), as ISO dates.
    def court_holidays(year, federal)
      sunday = Calendar.easter(year)
      days = [sunday - 47, Calendar.day_in(year, 12, 8)]
      if federal
        days.push(sunday - 48, Calendar.day_in(year, 8, 11), Calendar.day_in(year, 11, 1), Calendar.day_in(year, 11, 2))
        days.push(*[4, 3, 2, 1, 0].map { |n| sunday - n })
        days.push(*(1..6).map { |d| Calendar.day_in(year, 1, d) })
        days.push(*(20..31).map { |d| Calendar.day_in(year, 12, d) })
      end
      days.map { |day| IsoDate.iso_date(day) }
    end

    # The CPP count (R10, R11) of both criminal functions. `recess` is whether 20 December to 20 January suspends it.
    def criminal_due_date(fn, date, days, closed_days, recess, uf:, federal_court:)
      calendar = court_calendar(fn, uf, Options.check_bool(fn, "federalCourt", federal_court))
      start, closed = read(fn, date, days, closed_days)
      counts = ->(day) { !recess || outside_recess?(day) }
      open = ->(day) { counts.call(day) && calendar.call(day) && !closed.include?(day) }
      last = nth(fn, nth(fn, start, 1, open), days - 1, counts)
      IsoDate.iso_date(nth(fn, last - 1, 1, open))
    end

    # Whether a day is outside 20 December to 20 January (R8).
    def outside_recess?(day)
      month_day = IsoDate.iso_date(day)[5..].to_s
      month_day > "01-20" && month_day < "12-20"
    end

    # The days, the closed days and the start day, checked in that order (C-SIG-12): days (R2), closed_days (R3), date (R1).
    # Return the start day as a day number, and the closed days as day numbers.
    def read(fn, date, days, closed_days)
      raise Error.bad_argument(fn, "days", "legalDeadline.R2", "days must be a whole number, 1 or more") unless days.is_a?(Integer) && days >= 1

      closed = closed_days.is_a?(Array) ? closed_days.map { |day| IsoDate.parse_day(day) } : [nil]
      raise Error.bad_argument(fn, "closedDays", "legalDeadline.R3", "closedDays must be a list of dates") if closed.include?(nil)

      start = IsoDate.parse_day(date)
      raise Error.new(:invalid_input, fn, "legalDeadline.R1", "#{fn}: the date is not a real day") if start.nil?

      [start, closed]
    end

    # The n-th day after `from` that counts, or `from` when n is 0. It stops with out_of_range (R14) as soon as more days are
    # needed than are left up to 9999-12-31, so a huge n answers at once.
    def nth(fn, from, n, counts)
      day = from
      left = n
      while left.positive?
        day += 1
        raise Error.new(:out_of_range, fn, "legalDeadline.R14", "#{fn}: the due day is after 9999-12-31") if left > IsoDate::LAST - day + 1

        left -= 1 if counts.call(day)
      end
      day
    end

    private_class_method :court_calendar, :court_holidays, :criminal_due_date, :outside_recess?, :read, :nth
  end
end
