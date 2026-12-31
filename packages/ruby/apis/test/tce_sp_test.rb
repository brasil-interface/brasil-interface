# frozen_string_literal: true

require "minitest/autorun"
require_relative "../lib/brasil_interface/apis"

class TceSpTest < Minitest::Test
  TceSp = BrasilInterface::TceSp
  ApiError = BrasilInterface::ApiError
  Wire = BrasilInterface::Apis::Wire

  def test_query_validation_errors
    cases = [
      ["nope", "query"],
      [TceSp::RevenueQuery.new(municipality: 123, year: 2024, month: 1), "municipality"],
      [TceSp::RevenueQuery.new(municipality: "a" * 257, year: 2024, month: 1), "municipality"],
      [TceSp::RevenueQuery.new(municipality: "alfa/beta", year: 2024, month: 1), "municipality"],
      [TceSp::RevenueQuery.new(municipality: "alfa", year: "2024", month: 1), "year"],
      [TceSp::RevenueQuery.new(municipality: "alfa", year: 2101, month: 1), "year"],
      [TceSp::RevenueQuery.new(municipality: "alfa", year: 2024, month: 13), "month"]
    ]
    cases.each do |query, field|
      err = assert_raises(ApiError) { TceSp.list_revenues(query) }
      assert_equal [:invalid_argument, field, "tceSp.R2"], [err.kind, err.field, err.rule]
    end
  end

  def test_json_query_is_refused_before_request
    cases = [
      ["nope", "query", "tceSp.R2"],
      [{"extra" => 1}, "extra", "C-OPT-1"],
      [{"municipality" => "alfa", "year" => 2024}, "month", "tceSp.R2"]
    ]
    cases.each do |json, field, rule|
      err = assert_raises(ApiError) { TceSp.list_revenues(Wire.record("tceSp.listRevenues", TceSp::RevenueQuery, json)) }
      assert_equal [field, rule], [err.field, err.rule]
    end
  end
end
