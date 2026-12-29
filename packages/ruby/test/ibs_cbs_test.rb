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
  end

  def test_effective_rate_rejects_out_of_range_and_non_integer_values
    [[-1, 0], [0, -1], [1_000_001, 0], [0, 1_000_001], [9000.0, 0], ["9000", 0], [nil, 0]].each do |nominal, red|
      err = assert_raises(BrasilInterface::Error) { IBS_CBS.effective_rate(nominal, red) }
      assert_equal :invalid_input, err.kind
      assert_equal "ibsCbs.effectiveRate", err.function
      assert_equal "ibsCbs.R1", err.rule
    end
  end

  def test_calculate_computes_amounts_and_totals
    assert_equal(
      {cbs_cents: 900, ibs_uf_cents: 100, ibs_mun_cents: 0, ibs_total_cents: 100, total_cents: 1000},
      IBS_CBS.calculate(100_000, 9000, 1000, 0, 0).to_h
    )
    assert_equal(
      {cbs_cents: 3520, ibs_uf_cents: 4400, ibs_mun_cents: 2680, ibs_total_cents: 7080, total_cents: 10_600},
      IBS_CBS.calculate(100_000, 88_000, 110_000, 67_000, 600_000).to_h
    )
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
    ].each do |args|
      err = assert_raises(BrasilInterface::Error) { IBS_CBS.calculate(*args) }
      assert_equal :invalid_input, err.kind
      assert_equal "ibsCbs.calculate", err.function
      assert_equal "ibsCbs.R1", err.rule
    end
  end
end
