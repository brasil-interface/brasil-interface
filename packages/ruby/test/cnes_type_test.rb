# frozen_string_literal: true

require "test_helper"

class CnesTypeTest < Minitest::Test
  CNES_TYPE = BrasilInterface::CnesType

  def test_accepts_one_or_two_ascii_digits_with_optional_edge_whitespace
    ["01", "02", "22", "73", "85", "1", "2", "4", "5", "7", " 01 ", "\n73\n", " 1 "].each do |v|
      assert CNES_TYPE.valid?(v)
    end
  end

  def test_rejects_unknown_codes_wrong_shapes_and_non_ascii_digits
    ["00", "03", "06", "99", "0", "3", "6", "9", "", "   ", "001", "0 1", "1a", "A1", "01.", "０１", "٠١", "１"].each do |v|
      refute CNES_TYPE.valid?(v)
    end
  end

  def test_rejects_non_strings
    [nil, 1, 22, ["01"]].each { |v| refute CNES_TYPE.valid?(v) }
  end

  def test_enforces_256_code_point_limit
    assert CNES_TYPE.valid?("01" + " " * 254)
    refute CNES_TYPE.valid?("01" + " " * 255)
  end

  def test_get_returns_record_with_canonical_two_digit_code
    {
      "01" => {code: "01", description: "POSTO DE SAUDE"},
      "1" => {code: "01", description: "POSTO DE SAUDE"},
      "7" => {code: "07", description: "HOSPITAL ESPECIALIZADO"},
      " 5 " => {code: "05", description: "HOSPITAL GERAL"},
      "85" => {code: "85", description: "CENTRO DE IMUNIZACAO"}
    }.each do |input, expected|
      assert_equal expected, CNES_TYPE.get(input).to_h
    end
  end

  def test_get_returns_nil_for_invalid_or_unknown_values
    ["00", "03", "99", "3", "001", "0 1", "", "   ", "０１", "01" + " " * 255, nil, 1].each do |v|
      assert_nil CNES_TYPE.get(v)
    end
  end

  def test_list_returns_all_39_records_in_ascending_order
    items = CNES_TYPE.list
    codes = items.map(&:code)

    assert_equal 39, items.length
    assert_equal(
      [{code: "01", description: "POSTO DE SAUDE"}, {code: "85", description: "CENTRO DE IMUNIZACAO"}],
      [items.first.to_h, items.last.to_h]
    )
    assert_equal codes.sort.uniq, codes
  end

  def test_list_returns_a_fresh_array_each_call
    items = CNES_TYPE.list
    items.clear

    assert_equal 39, CNES_TYPE.list.length
  end
end
