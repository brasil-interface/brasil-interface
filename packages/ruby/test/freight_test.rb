# frozen_string_literal: true

require "test_helper"

class FreightTest < Minitest::Test
  FREIGHT = BrasilInterface::Freight
  TRIP = {date: "2026-10-15", table: "A", cargo: "granel_solido", axles: 7, distance_km: "300"}.freeze

  def calculate(**patch)
    FREIGHT.calculate(FREIGHT::FreightInput.new(**TRIP, **patch))
  end

  def test_gives_the_floor_and_the_coefficients_used
    assert_equal(
      {floor: "3289.82", ccd: "8.2316", cc: "820.34", axles: 7, act: "Portaria SUROC nº 22/2026",
       valid_from: "2026-09-30", valid_until: "2027-01-06"},
      calculate.to_h
    )
  end

  def test_adds_92_percent_of_the_distance_cost_of_an_empty_return
    assert_equal "5561.74", calculate(empty_return_km: "300").floor
    assert_equal "3289.82", calculate(empty_return_km: nil).floor
  end

  def test_rounds_a_tie_up
    assert_equal "709.91", calculate(axles: 3, distance_km: "30").floor
  end

  def test_keeps_two_places_when_the_cents_are_below_ten
    assert_equal "828.57", calculate(distance_km: "1").floor
    assert_equal "836.06", calculate(distance_km: "1.91").floor
  end

  def test_uses_the_next_lower_axle_column
    assert_equal 7, calculate(axles: 8).axles
    assert_equal 9, calculate(axles: 12).axles
  end

  def test_uses_a_filled_cell_for_a_blank_one
    assert_equal 4, calculate(table: "B", axles: 3).axles
    assert_equal 6, calculate(cargo: "carga_granel_pressurizada").axles
  end

  def test_the_first_and_last_day_of_the_table_are_in_force
    %w[2026-09-30 2027-01-06].each { |date| assert_equal "3289.82", calculate(date:).floor }
  end

  def test_refuses_a_bad_field
    [
      [{date: "2026-02-30"}, :invalid_input, "freight.R1", :any],
      [{distance_km: "0"}, :invalid_argument, "freight.R2", "distanceKm"],
      [{distance_km: 300}, :invalid_argument, "freight.R2", "distanceKm"],
      [{distance_km: "300\n"}, :invalid_argument, "freight.R2", "distanceKm"],
      [{empty_return_km: "-1"}, :invalid_argument, "freight.R2", "emptyReturnKm"],
      [{date: "2026-09-29"}, :out_of_range, "freight.R3", :any],
      [{date: "2027-07-21"}, :out_of_range, "freight.R3", :any],
      [{axles: 1}, :invalid_argument, "freight.R4", "axles"],
      [{axles: 2.5}, :invalid_argument, "freight.R4", "axles"],
      [{table: "E"}, :invalid_argument, "freight.R5", "table"],
      [{cargo: "madeira"}, :invalid_argument, "freight.R5", "cargo"]
    ].each do |patch, kind, rule, field|
      assert_error(kind, "freight.calculate", rule, field:) { calculate(**patch) }
    end
  end

  def test_refuses_an_unknown_field_of_the_wire_record
    assert_error(:invalid_argument, "freight.calculate", "C-OPT-1", field: "axels") do
      BrasilInterface::Wire.record("freight.calculate", FREIGHT::FreightInput, {"axels" => 7})
    end
  end

  def test_refuses_a_value_that_is_not_the_record
    [nil, "trip", [], {}].each do |bad|
      assert_error(:invalid_argument, "freight.calculate", "freight.R1", field: "fields") { FREIGHT.calculate(bad) }
    end
  end
end
