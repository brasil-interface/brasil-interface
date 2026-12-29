# frozen_string_literal: true

module BrasilInterface
  # The holiday rows and the business days of a scope, shared by date and legalDeadline. Internal: not in the public signatures.
  module Calendar
    module_function

    # The national rows and the UF's. A UF with a row on hold is unsupported for every day (`rule`, date.R7 by default).
    def rows_for(fn, uf, rule = "date.R7")
      scope = uf.nil? ? "BR" : Normalise.uf(fn, uf)
      rows = Tables::DATE_HOLIDAYS.select { |row| row[0] == "BR" || row[0] == scope }
      raise Error.new(:unsupported, fn, rule, "#{fn}: the holidays of #{scope} are on hold") if rows.any? { |row| row[4] == "unsupported" }

      rows.select { |row| row[4] == "holiday" }
    end

    # The ISO date a row gives in `year`, or nil when its law is not in force that day (R5).
    def date_of(row, year)
      _uf, rule, valid_from, valid_until = row
      date = IsoDate.iso_date(day_of_rule(rule.to_s, year))
      from = valid_from || date
      til = valid_until || date
      date if date.between?(from, til)
    end

    # The day (Julian day number) a rule gives in `year`: MM-DD, easter plus or minus n, or the rule of SC (R13).
    def day_of_rule(rule, year)
      if rule.start_with?("easter")
        easter(year) + rule.delete_prefix("easter").to_i
      elsif rule == "date.R13"
        # SC, 25 November: a weekday moves to the next Sunday.
        day = day_in(year, 11, 25)
        w = IsoDate.weekday(day)
        (w.zero? || w == 6) ? day : day + 7 - w
      else
        day_in(year, rule[0, 2].to_i, rule[3..].to_i)
      end
    end

    # Easter Sunday of a year, as a day (date.R11: Meeus, Jones and Butcher).
    def easter(year)
      a = year % 19
      b = year / 100
      c = year % 100
      g = (b - (b + 8) / 25 + 1) / 3
      h = (19 * a + b - b / 4 - g + 15) % 30
      l = (32 + 2 * (b % 4) + 2 * (c / 4) - h - (c % 4)) % 7
      m = (a + 11 * h + 22 * l) / 451
      n = h + l - 7 * m + 114
      day_in(year, n / 31, n % 31 + 1)
    end

    def day_in(year, month, day)
      Date.new(year, month, day, Date::GREGORIAN).jd
    end

    # The business-day test of one scope's rows (R17). A year's holidays are read once, when a walk first reaches
    # that year (DEC-261).
    def business_days(rows)
      years = {} #: Hash[Integer, Array[String]]
      lambda do |day|
        next false if [0, 6].include?(IsoDate.weekday(day))

        year = Date.jd(day, Date::GREGORIAN).year
        years[year] ||= rows.filter_map { |row| date_of(row, year) }
        !years[year].include?(IsoDate.iso_date(day))
      end
    end
  end
end
