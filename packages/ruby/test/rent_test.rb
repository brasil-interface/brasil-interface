# frozen_string_literal: true

require "test_helper"

class RentTest < Minitest::Test
  FN = "rent.adjust"
  FLAT = Array.new(12, "0.00").freeze

  def test_multiplies_the_monthly_changes_and_rounds_half_up
    result = BrasilInterface::Rent.adjust("1000.00", Array.new(12, "1"))

    assert_equal ["1126.83", "1.12682503"], [result.amount, result.factor]
    assert_equal "1.01", BrasilInterface::Rent.adjust("1.00", ["0.5", *FLAT.drop(1)]).amount
  end

  def test_lowers_the_rent_when_the_index_falls
    assert_equal "900.00", BrasilInterface::Rent.adjust("1000.00", ["-10", *FLAT.drop(1)]).amount
  end

  def test_checks_the_changes_then_the_amount
    assert_error(:invalid_argument, FN, "rent.R2", field: "monthlyRates") { BrasilInterface::Rent.adjust("x", ["x"]) }
    assert_error(:invalid_argument, FN, "rent.R3", field: "monthlyRates") { BrasilInterface::Rent.adjust("x", []) }
    assert_error(:invalid_input, FN, "rent.R1") { BrasilInterface::Rent.adjust("x", FLAT) }
  end

  def test_refuses_a_rent_of_one_trillion_or_more
    [["1000000000000.00", "-50"], ["999999999999.99", "0.01"]].each do |amount, rate|
      assert_error(:out_of_range, FN, "rent.R8") { BrasilInterface::Rent.adjust(amount, [rate, *FLAT.drop(1)]) }
    end
  end

  def test_refuses_a_list_that_is_not_a_list_of_changes
    assert_error(:invalid_argument, FN, "rent.R2", field: "monthlyRates") { BrasilInterface::Rent.adjust("1", nil) }
    assert_error(:invalid_argument, FN, "rent.R2", field: "monthlyRates") { BrasilInterface::Rent.adjust("1", [0.5, *FLAT.drop(1)]) }
  end

  def test_refuses_a_change_that_is_not_an_sgs_number
    ["0.5\n", "\u0660.5", " 0.5", "1.", ".5", "1234", "0.12345678901", "\xFF".dup.force_encoding("UTF-8")].each do |rate|
      assert_error(:invalid_argument, FN, "rent.R2", field: "monthlyRates") { BrasilInterface::Rent.adjust("1", [rate, *FLAT.drop(1)]) }
    end
  end

  def test_refuses_a_change_of_minus_one_hundred_or_less
    assert_error(:invalid_argument, FN, "rent.R2", field: "monthlyRates") { BrasilInterface::Rent.adjust("1", ["-100", *FLAT.drop(1)]) }
  end

  def test_counts_the_months_from_12_to_600
    assert_equal "1000.00", BrasilInterface::Rent.adjust("1000.00", Array.new(600, "0")).amount
    assert_error(:invalid_argument, FN, "rent.R3", field: "monthlyRates") { BrasilInterface::Rent.adjust("1", Array.new(601, "0")) }
  end

  def test_refuses_an_amount_that_is_not_like_the_currency_format
    ["1000,00", "-1.00", "1.001", "1.", "", nil, "1000.00\u0000x"].each do |amount|
      assert_error(:invalid_input, FN, "rent.R1") { BrasilInterface::Rent.adjust(amount, FLAT) }
    end
  end

  def test_trims_the_amount_as_the_currency_format_does
    assert_equal "1000.00", BrasilInterface::Rent.adjust(" 1000.00\n", FLAT).amount
  end
end
