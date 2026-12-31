# frozen_string_literal: true

module BrasilInterface
  # ibsCbs: regular-regime CBS and IBS calculation per LC 214/2025 with HALF_EVEN rounding (ibsCbs.R1 to R3).
  module IbsCbs
    # Input fields for `calculate`: base amount in cents and rates in 1/10000 of a percent (ibsCbs.R1).
    IbsCbsInput = Data.define(:base_cents, :cbs_rate, :ibs_uf_rate, :ibs_mun_rate, :reduction_rate)
    # Result of `calculate`: CBS, state IBS, municipal IBS, and totals in cents (ibsCbs.R3).
    IbsCbsResult = Data.define(:cbs_cents, :ibs_uf_cents, :ibs_mun_cents, :ibs_total_cents, :total_cents)

    SCALE = 1_000_000
    MAX_RATE = 1_000_000

    module_function

    # Computes the effective rate after reduction in 1/10000 of a percent with HALF_EVEN rounding (ibsCbs.R1, R2).
    def effective_rate(nominal_rate, reduction_rate)
      nominal = parse_rate(nominal_rate)
      reduction = parse_rate(reduction_rate)
      unless nominal && reduction
        raise Error.new(
          :invalid_input,
          "ibsCbs.effectiveRate",
          "ibsCbs.R1",
          "ibsCbs.effectiveRate: rates must be integers between 0 and 1000000"
        )
      end

      mul_div_half_even(nominal, SCALE - reduction)
    end

    # Computes regular-regime CBS and IBS (UF + municipal) amounts in cents with HALF_EVEN rounding (ibsCbs.R1 to R3).
    def calculate(fields)
      unless fields.is_a?(IbsCbsInput)
        raise Error.bad_argument("ibsCbs.calculate", "fields", "ibsCbs.R1", "fields must be an IbsCbsInput")
      end

      raw_base = fields.base_cents
      base = (raw_base.is_a?(Integer) && raw_base >= 0) ? raw_base : nil
      cbs = parse_rate(fields.cbs_rate)
      ibs_uf = parse_rate(fields.ibs_uf_rate)
      ibs_mun = parse_rate(fields.ibs_mun_rate)
      reduction = parse_rate(fields.reduction_rate)
      unless base && cbs && ibs_uf && ibs_mun && reduction
        raise Error.new(
          :invalid_input,
          "ibsCbs.calculate",
          "ibsCbs.R1",
          "ibsCbs.calculate: baseCents must be >= 0 and rates must be integers between 0 and 1000000"
        )
      end

      cbs_cents = mul_div_half_even(base, effective_rate(cbs, reduction))
      ibs_uf_cents = mul_div_half_even(base, effective_rate(ibs_uf, reduction))
      ibs_mun_cents = mul_div_half_even(base, effective_rate(ibs_mun, reduction))
      ibs_total_cents = ibs_uf_cents + ibs_mun_cents
      total_cents = cbs_cents + ibs_total_cents

      IbsCbsResult.new(
        cbs_cents: cbs_cents,
        ibs_uf_cents: ibs_uf_cents,
        ibs_mun_cents: ibs_mun_cents,
        ibs_total_cents: ibs_total_cents,
        total_cents: total_cents
      )
    end

    def parse_rate(value)
      (value.is_a?(Integer) && value >= 0 && value <= MAX_RATE) ? value : nil
    end

    def mul_div_half_even(a, b)
      q, r = (a * b).divmod(SCALE)
      twice = r * 2
      q += 1 if twice > SCALE || (twice == SCALE && q.odd?)
      q
    end

    private_class_method :parse_rate, :mul_div_half_even
    private_constant :SCALE, :MAX_RATE
  end
end
