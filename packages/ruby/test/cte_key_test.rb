# frozen_string_literal: true

require "test_helper"

class CteKeyTest < Minitest::Test
  KEY = BrasilInterface::CteKey
  INPUT = BrasilInterface::CteKey::CteKeyInput
  VALID = "35260747300005000101570010000000011000000010"
  MDFE = "35260747300005000101580010000000011000000014"
  NFE = "35260747300005000101550010000000011000000013"
  FIELDS = {uf: "35", year_month: "2026-07", issuer: "47300005000101", model: "57", series: "1", number: "1",
            emission_type: "1", numeric_code: "00000001"}

  def test_accepts_its_own_key_and_refuses_a_wrong_digit
    assert KEY.valid?(VALID)
    refute KEY.valid?("#{VALID[0, 43]}9")
  end

  def test_refuses_another_model_and_a_value_that_is_not_text
    refute KEY.valid?(MDFE)
    refute KEY.valid?(NFE)
    refute KEY.valid?(nil)
  end

  def test_format_and_parse_do_not_check_the_digit
    wrong = "#{VALID[0, 43]}9"

    assert_equal wrong.scan(/.{4}/).join(" "), KEY.format(wrong)
    assert_equal wrong, KEY.parse(" #{KEY.format(wrong)} ")
  end

  def test_a_wrong_length_is_r1
    assert_error(:invalid_input, "cteKey.parse", "cteKey.R1") { KEY.parse(VALID[1..]) }
    assert_error(:invalid_input, "cteKey.parse", "cteKey.R1") { KEY.parse("1" * 257) }
  end

  def test_a_symbol_is_r2_and_a_letter_in_a_digit_position_is_r4
    assert_error(:invalid_input, "cteKey.parse", "cteKey.R2") { KEY.parse(VALID.sub("3526", "35-26")) }
    assert_error(:invalid_input, "cteKey.parse", "cteKey.R4") { KEY.parse("A#{VALID[1..]}") }
  end

  def test_another_model_is_r5
    assert_error(:invalid_input, "cteKey.parse", "cteKey.R5") { KEY.parse(NFE) }
  end

  def test_get_info_reads_the_fields_of_a_valid_key_only
    assert_equal({uf: "35", year_month: "2026-07", issuer: "47300005000101", model: "57", series: "001", number: "000000001",
                  emission_type: "1", numeric_code: "00000001", check_digit: "0"}, KEY.get_info(VALID).to_h)
    assert_error(:invalid_check_digit, "cteKey.getInfo", "cteKey.R6") { KEY.get_info("#{VALID[0, 43]}9") }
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
      assert_equal expected, KEY.get_info(KEY.build(INPUT.new(**FIELDS.merge(issuer:)))).issuer
    end
  end

  def test_build_names_the_first_wrong_field_by_its_spec_name
    [
      [:uf, "20", "R12", "uf"],
      [:year_month, "2008-12", "R13", "yearMonth"],
      [:year_month, "2026-13", "R13", "yearMonth"],
      [:issuer, "00000000000000", "R14", "issuer"],
      [:issuer, "00117286809725", "R14", "issuer"],
      [:model, "55", "R5", "model"],
      [:model, "toString", "R5", "model"],
      [:series, "1000", "R15", "series"],
      [:number, "000", "R15", "number"],
      [:emission_type, "2", "R16", "emissionType"],
      [:emission_type, "", "R16", "emissionType"],
      [:emission_type, "13", "R16", "emissionType"],
      [:numeric_code, "1", "R17", "numericCode"],
      [:number, 1, "R11", "number"],
      [:uf, nil, "R11", "uf"]
    ].each do |name, value, rule, field|
      assert_error(:invalid_argument, "cteKey.build", "cteKey.#{rule}", field:) do
        KEY.build(INPUT.new(**FIELDS.merge(name => value)))
      end
    end
  end

  def test_build_refuses_an_emission_type_the_model_does_not_have
    assert_error(:invalid_argument, "cteKey.build", "cteKey.R16", field: "emissionType") do
      KEY.build(INPUT.new(**FIELDS.merge(model: "64", emission_type: "5")))
    end
  end

  def test_build_through_the_registry_takes_the_eval_names
    build = BrasilInterface::REGISTRY.fetch("cteKey.build").first

    assert_equal VALID, build.call([camel(FIELDS)], {})
    assert_error(:invalid_argument, "cteKey.build", "cteKey.R11", field: "number") { build.call([camel(FIELDS.except(:number))], {}) }
    assert_error(:invalid_argument, "cteKey.build", "C-OPT-1", field: "serie") { build.call([camel(FIELDS).merge("serie" => "1")], {}) }
  end

  def test_build_refuses_a_value_that_is_not_a_record
    assert_error(:invalid_argument, "cteKey.build", "cteKey.R11", field: "fields") { KEY.build(nil) }
  end

  private

  def camel(hash)
    hash.to_h { |name, value| [name.to_s.gsub(/_(\w)/) { Regexp.last_match(1).upcase }, value] }
  end
end
