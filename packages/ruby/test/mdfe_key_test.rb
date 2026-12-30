# frozen_string_literal: true

require "test_helper"

class MdfeKeyTest < Minitest::Test
  KEY = BrasilInterface::MdfeKey
  INPUT = BrasilInterface::MdfeKey::MdfeKeyInput
  VALID = "35260747300005000101580010000000011000000014"
  CTE = "35260747300005000101570010000000011000000010"
  NFE = "35260747300005000101550010000000011000000013"
  FIELDS = {uf: "35", year_month: "2026-07", issuer: "47300005000101", series: "1", number: "1", emission_type: "1",
            numeric_code: "00000001"}

  def test_accepts_its_own_key_and_refuses_a_wrong_digit
    assert KEY.valid?(VALID)
    refute KEY.valid?("#{VALID[0, 43]}5")
  end

  def test_refuses_another_model_and_a_value_that_is_not_text
    refute KEY.valid?(CTE)
    refute KEY.valid?(NFE)
    refute KEY.valid?(nil)
  end

  def test_format_and_parse_do_not_check_the_digit
    wrong = "#{VALID[0, 43]}5"

    assert_equal wrong.scan(/.{4}/).join(" "), KEY.format(wrong)
    assert_equal wrong, KEY.parse(" #{KEY.format(wrong)} ")
  end

  def test_a_wrong_length_is_r1
    assert_error(:invalid_input, "mdfeKey.parse", "mdfeKey.R1") { KEY.parse(VALID[1..]) }
    assert_error(:invalid_input, "mdfeKey.parse", "mdfeKey.R1") { KEY.parse("1" * 257) }
  end

  def test_a_symbol_is_r2_and_a_letter_in_a_digit_position_is_r4
    assert_error(:invalid_input, "mdfeKey.parse", "mdfeKey.R2") { KEY.parse(VALID.sub("3526", "35-26")) }
    assert_error(:invalid_input, "mdfeKey.parse", "mdfeKey.R4") { KEY.parse("A#{VALID[1..]}") }
  end

  def test_another_model_is_r5
    assert_error(:invalid_input, "mdfeKey.parse", "mdfeKey.R5") { KEY.parse(CTE) }
  end

  def test_get_info_reads_the_fields_of_a_valid_key_only
    assert_equal({uf: "35", year_month: "2026-07", issuer: "47300005000101", model: "58", series: "001", number: "000000001",
                  emission_type: "1", numeric_code: "00000001", check_digit: "4"}, KEY.get_info(VALID).to_h)
    assert_error(:invalid_check_digit, "mdfeKey.getInfo", "mdfeKey.R6") { KEY.get_info("#{VALID[0, 43]}5") }
  end

  def test_build_pads_the_fields_and_computes_the_digit
    assert_equal VALID, KEY.build(INPUT.new(**FIELDS))
  end

  def test_build_takes_the_cnpj_or_the_cpf
    [
      ["47.300.005/0001-01", "47300005000101"],
      ["12.abc.345/01de-35", "12ABC34501DE35"],
      ["172.868.097-25", "00017286809725"],
      ["00017286809725", "00017286809725"]
    ].each do |issuer, expected|
      assert_equal expected, KEY.get_info(KEY.build(INPUT.new(**FIELDS.merge(issuer:, emission_type: "3")))).issuer
    end
  end

  def test_build_names_the_first_wrong_field_by_its_spec_name
    [
      [:uf, "20", "R12", "uf"],
      [:year_month, "2011-12", "R13", "yearMonth"],
      [:year_month, "2026-00", "R13", "yearMonth"],
      [:issuer, "00000000000000", "R14", "issuer"],
      [:series, "1000", "R15", "series"],
      [:number, "0", "R15", "number"],
      [:emission_type, "4", "R16", "emissionType"],
      [:numeric_code, "x", "R17", "numericCode"],
      [:issuer, "17286809725", "R18", "series"],
      [:series, "920", "R18", "series"],
      [:series, "969", "R18", "series"],
      [:number, 1, "R11", "number"],
      [:uf, nil, "R11", "uf"]
    ].each do |name, value, rule, field|
      assert_error(:invalid_argument, "mdfeKey.build", "mdfeKey.#{rule}", field:) do
        KEY.build(INPUT.new(**FIELDS.merge(name => value)))
      end
    end
  end

  def test_build_takes_a_cpf_in_the_series_of_a_person
    key = KEY.build(INPUT.new(**FIELDS.merge(issuer: "17286809725", series: "920")))

    assert_equal "920", KEY.get_info(key).series
  end

  def test_build_refuses_the_first_wrong_field_and_a_model_it_does_not_take
    assert_error(:invalid_argument, "mdfeKey.build", "mdfeKey.R15", field: "number") do
      KEY.build(INPUT.new(**FIELDS.merge(number: "0", numeric_code: "x")))
    end
    assert_error(:invalid_argument, "mdfeKey.build", "C-OPT-1", field: "model") do
      BrasilInterface::REGISTRY.fetch("mdfeKey.build").first.call([camel(FIELDS).merge("model" => "58")], {})
    end
  end

  def test_build_through_the_registry_takes_the_eval_names
    build = BrasilInterface::REGISTRY.fetch("mdfeKey.build").first

    assert_equal VALID, build.call([camel(FIELDS)], {})
    assert_error(:invalid_argument, "mdfeKey.build", "mdfeKey.R11", field: "series") { build.call([camel(FIELDS.except(:series))], {}) }
  end

  def test_build_refuses_a_value_that_is_not_a_record
    assert_error(:invalid_argument, "mdfeKey.build", "mdfeKey.R11", field: "fields") { KEY.build(nil) }
  end

  private

  def camel(hash)
    hash.to_h { |name, value| [name.to_s.gsub(/_(\w)/) { Regexp.last_match(1).upcase }, value] }
  end
end
