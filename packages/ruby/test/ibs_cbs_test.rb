# frozen_string_literal: true

require "test_helper"

class IbsCbsTest < Minitest::Test
  IBS_CBS = BrasilInterface::IbsCbs

  def test_effective_rate_with_no_and_partial_reduction
    assert_equal 9000, IBS_CBS.effective_rate(9000, 0)
    assert_equal 3600, IBS_CBS.effective_rate(9000, 600_000)
    assert_equal 0, IBS_CBS.effective_rate(9000, 1_000_000)
  end

  def test_effective_rate_uses_half_even_rounding
    assert_equal 2, IBS_CBS.effective_rate(3, 500_000)
    assert_equal 2, IBS_CBS.effective_rate(5, 500_000)
    assert_equal 1, IBS_CBS.effective_rate(1, 300_000)
  end

  def test_effective_rate_rejects_out_of_range_and_non_integer_values
    [[-1, 0], [0, -1], [1_000_001, 0], [0, 1_000_001], [9000.0, 0], ["9000", 0], [nil, 0]].each do |nominal, red|
      assert_error(:invalid_input, "ibsCbs.effectiveRate", "ibsCbs.R1") { IBS_CBS.effective_rate(nominal, red) }
    end
  end

  def test_calculate_computes_amounts_and_totals
    input = IBS_CBS::IbsCbsInput.new(
      base_cents: 100_000, cbs_rate: 9000, ibs_uf_rate: 1000, ibs_mun_rate: 0, reduction_rate: 0
    )

    assert_equal(
      {cbs_cents: 900, ibs_uf_cents: 100, ibs_mun_cents: 0, ibs_total_cents: 100, total_cents: 1000},
      IBS_CBS.calculate(input).to_h
    )
    reduced = IBS_CBS::IbsCbsInput.new(
      base_cents: 100_000, cbs_rate: 88_000, ibs_uf_rate: 110_000, ibs_mun_rate: 67_000, reduction_rate: 600_000
    )

    assert_equal(
      {cbs_cents: 3520, ibs_uf_cents: 4400, ibs_mun_cents: 2680, ibs_total_cents: 7080, total_cents: 10_600},
      IBS_CBS.calculate(reduced).to_h
    )
  end

  def test_calculate_rejects_non_input_record
    [nil, {}, "bad"].each do |value|
      assert_error(:invalid_argument, "ibsCbs.calculate", "ibsCbs.R1", field: "fields") { IBS_CBS.calculate(value) }
    end
  end

  def test_calculate_rejects_invalid_base_or_rates
    [
      [-1, 9000, 1000, 0, 0],
      [100_000, -1, 1000, 0, 0],
      [100_000, 9000, 1_000_001, 0, 0],
      [100_000, 9000, 1000, -1, 0],
      [100_000, 9000, 1000, 0, 1_000_001],
      [100_000.0, 9000, 1000, 0, 0],
      [nil, 9000, 1000, 0, 0]
    ].each do |base_cents, cbs_rate, ibs_uf_rate, ibs_mun_rate, reduction_rate|
      input = IBS_CBS::IbsCbsInput.new(
        base_cents: base_cents,
        cbs_rate: cbs_rate,
        ibs_uf_rate: ibs_uf_rate,
        ibs_mun_rate: ibs_mun_rate,
        reduction_rate: reduction_rate
      )
      assert_error(:invalid_input, "ibsCbs.calculate", "ibsCbs.R1") { IBS_CBS.calculate(input) }
    end
  end
end
