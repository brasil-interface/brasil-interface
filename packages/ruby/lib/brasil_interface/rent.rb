# frozen_string_literal: true

module BrasilInterface
  # Rent adjusted by a price index, month by month, by the method of the Banco Central (rent.R1 to R8).
  module Rent
    # What {adjust} returns: the adjusted rent with two places, and the accumulated factor with eight.
    RentAdjustment = Data.define(:amount, :factor)

    FN = "rent.adjust"
    AMOUNT = /\A(?<whole>[0-9]+)(?:\.(?<cents>[0-9]{1,2}))?\z/
    RATE = /\A(?<sign>-?)(?<whole>[0-9]{1,3})(?:\.(?<places>[0-9]{1,10}))?\z/
    # 100%, in units of 0.0000000001%.
    ONE = 1_000_000_000_000
    FACTOR_SCALE = 100_000_000 # 10**8, the factor's eight places
    LIMIT = 100_000_000_000_000 # R8, in centavos

    module_function

    # Return the rent adjusted by the accumulated change of a price index, by the method of the Banco Central (rent.R4).
    # `amount` is the rent of today, like "1500.00". `monthly_rates` lists the change of each month in percent, like "0.52",
    # from 12 to 600 months; `bcbSgs.ipca` gives them for the IPCA. A fall of the index lowers the rent (rent.R7).
    # Raises invalid_argument for bad monthly_rates, invalid_input for a bad amount, out_of_range for a rent of one trillion
    # or more.
    def adjust(amount, monthly_rates)
      factor = factor_of(monthly_rates)
      match = AMOUNT.match(Normalise.bounded(amount).to_s)
      raise Error.new(:invalid_input, FN, "rent.R1", "#{FN}: amount is not like 1234.5") if match.nil?

      today = "#{match[:whole]}#{match[:cents].to_s.ljust(2, "0")}".to_i
      adjusted = rounded(today * factor, FACTOR_SCALE)
      raise Error.new(:out_of_range, FN, "rent.R8", "#{FN}: the rent is one trillion or more") if today >= LIMIT || adjusted >= LIMIT

      RentAdjustment.new(amount: decimal(adjusted, 2), factor: decimal(factor, 8))
    end

    # The exact product of the monthly changes (rent.R2 to R4), rounded to eight places (R5).
    def factor_of(monthly_rates)
      rates = monthly_rates.is_a?(Array) ? monthly_rates.map { |value| rate_of(value) } : [nil]
      raise Error.bad_argument(FN, "monthlyRates", "rent.R2", "monthlyRates must be a list like 0.52") if rates.include?(nil)
      raise Error.bad_argument(FN, "monthlyRates", "rent.R3", "monthlyRates must have 12 to 600 months") unless rates.length.between?(12, 600)

      product = rates.compact.reduce(1) { |all, rate| all * (ONE + rate) }
      rounded(product * FACTOR_SCALE, ONE.pow(rates.length).to_i)
    end

    # A monthly change in units of 0.0000000001%, or nil when it is not one (rent.R2). The items are not trimmed.
    def rate_of(value)
      text = Normalise.text(value)
      match = text && RATE.match(text)
      return nil if match.nil?

      rate = "#{match[:sign]}#{match[:whole]}#{match[:places].to_s.ljust(10, "0")}".to_i
      rate if rate > -ONE
    end

    # `n / d`, rounded half up.
    def rounded(n, d)
      (2 * n + d) / (2 * d)
    end

    # A whole number of units as a decimal with `places` places.
    def decimal(units, places)
      whole, frac = units.divmod(10**places)
      "#{whole}.#{frac.to_s.rjust(places, "0")}"
    end

    private_class_method :factor_of, :rate_of, :rounded, :decimal
    private_constant :FN, :AMOUNT, :RATE, :ONE, :FACTOR_SCALE, :LIMIT
  end
end
