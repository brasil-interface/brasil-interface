# frozen_string_literal: true

require "test_helper"

class CourtTest < Minitest::Test
  COURT = BrasilInterface::Court

  def test_get_finds_a_code_with_separators_at_any_place
    ["8.26", "826", "8-26", " 8 26 ", "8..26", "826#{" " * 253}"].each do |v|
      assert COURT.valid?(v)
      assert_equal ["826", "8", "26", "TJSP", "Tribunal de Justiça de São Paulo"], COURT.get(v).to_h.values
    end
  end

  def test_get_follows_the_annex_order_of_the_states
    assert_equal "TRE-SE", COURT.get("6.25").acronym
    assert_equal "TRE-SP", COURT.get("6.26").acronym
  end

  def test_get_gives_nil_for_anything_else
    ["4.07", "6.90", "8.28", "9.14", "8/26", "82", "8260", "\uFF18\uFF12\uFF16", "", "826#{" " * 254}", "826\xFF", nil,
      826].each do |v|
      refute COURT.valid?(v), v.inspect
      assert_nil COURT.get(v), v.inspect
    end
  end

  def test_list_gives_the_107_codes_in_order
    codes = COURT.list.map(&:code)

    assert_equal 107, codes.length
    assert_equal codes.sort, codes
  end
end
