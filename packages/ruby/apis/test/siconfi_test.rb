# frozen_string_literal: true

require "test_helper"
require_relative "support"
require "brasil_interface/apis"
require "brasil_interface/apis/registry"

# The SICONFI client: validation, option, pagination and shape paths not covered by replay fixtures.
class ApisSiconfiTest < Minitest::Test
  include ApisSupport

  def expect_error(kind, rule)
    error = assert_raises(BrasilInterface::ApiError) { yield }
    assert_equal [kind, rule], [error.kind, error.rule]
  end

  def rreo(year: 2024, period: 1, entity_code: 35, statement_type: nil, annex: nil)
    BrasilInterface::Siconfi::RreoQuery.new(year:, period:, entity_code:, statement_type:, annex:)
  end

  def rgf(year: 2024, period: 1, entity_code: 35, power: "E", periodicity: nil, statement_type: nil, annex: nil)
    BrasilInterface::Siconfi::RgfQuery.new(year:, period:, entity_code:, power:, periodicity:, statement_type:, annex:)
  end

  def dca(year: 2023, entity_code: 35, annex: nil)
    BrasilInterface::Siconfi::DcaQuery.new(year:, entity_code:, annex:)
  end

  def test_optional_query_fields_may_be_left_out
    rreo = BrasilInterface::Siconfi::RreoQuery.new(year: 2024, period: 1, entity_code: 35)
    rgf = BrasilInterface::Siconfi::RgfQuery.new(year: 2024, period: 1, entity_code: 35, power: "E")
    dca = BrasilInterface::Siconfi::DcaQuery.new(year: 2023, entity_code: 35)

    assert_equal [nil, nil], [rreo.statement_type, rreo.annex]
    assert_equal [nil, nil, nil], [rgf.periodicity, rgf.statement_type, rgf.annex]
    assert_nil dca.annex
  end

  def test_validation_and_option_errors
    expect_error(:invalid_argument, "siconfi.R4") { BrasilInterface::Siconfi.get_rreo("bad") }
    expect_error(:invalid_argument, "siconfi.R5") { BrasilInterface::Siconfi.get_rgf("bad") }
    expect_error(:invalid_argument, "siconfi.R6") { BrasilInterface::Siconfi.get_dca("bad") }
    expect_error(:invalid_argument, "siconfi.R4") { BrasilInterface::Apis::REGISTRY["siconfi.getRreo"][0].call(["bad"], {}) }
    expect_error(:invalid_argument, "C-OPT-1") { BrasilInterface::Apis::REGISTRY["siconfi.getRreo"][0].call([{"year" => 2024, "extra" => 1}], {}) }
    expect_error(:invalid_input, "siconfi.R4") { BrasilInterface::Siconfi.get_rreo(rreo(year: "x")) }
    expect_error(:invalid_argument, "siconfi.R4") { BrasilInterface::Siconfi.get_rreo(rreo(statement_type: "bad")) }
    expect_error(:invalid_argument, "siconfi.R4") { BrasilInterface::Apis::REGISTRY["siconfi.getRreo"][0].call([{"year" => 2024, "period" => 1, "entityCode" => 35, "statementType" => "bad"}], {}) }
    expect_error(:invalid_argument, "siconfi.R7") { BrasilInterface::Siconfi.get_rreo(rreo(annex: "a" * 257)) }
    expect_error(:invalid_argument, "siconfi.R7") { BrasilInterface::Siconfi.get_rreo(rreo(annex: "a\xED\xA0\x80")) }
    expect_error(:invalid_argument, "siconfi.R7") { BrasilInterface::Siconfi.get_rreo(rreo(annex: "   ")) }
    expect_error(:invalid_argument, "siconfi.R5") { BrasilInterface::Siconfi.get_rgf(rgf(power: "E" * 257)) }
    expect_error(:invalid_argument, "siconfi.R5") { BrasilInterface::Siconfi.get_rgf(rgf(power: "E\xED\xA0\x80")) }
    expect_error(:invalid_argument, "siconfi.R5") { BrasilInterface::Siconfi.get_rgf(rgf(power: "EE")) }
    expect_error(:invalid_argument, "siconfi.R5") { BrasilInterface::Siconfi.get_rgf(rgf(period: 3, periodicity: :semestral)) }
    expect_error(:invalid_argument, "siconfi.R5") { BrasilInterface::Siconfi.get_rgf(rgf(periodicity: :bad)) }
    expect_error(:invalid_argument, "siconfi.R5") { BrasilInterface::Siconfi.get_rgf(rgf(statement_type: :bad)) }
  end

  def test_pagination_annex_and_shape_errors
    with_reply(ok('{"items": [], "hasMore": "yes"}')) do
      expect_error(:upstream, "siconfi.R2") { BrasilInterface::Siconfi.list_entities }
    end
    with_reply(ok('{"items": [{}], "hasMore": true}')) do
      expect_error(:upstream, "siconfi.R2") { BrasilInterface::Siconfi.list_entities }
    end
    with_reply(ok('{"items": [{"cod_ibge": 9007199254740992}], "hasMore": false}')) do
      expect_error(:upstream, "C-ERR-2") { BrasilInterface::Siconfi.list_entities }
    end
    with_reply(ok('{"items": [{"cod_ibge": 9007199254740992, "ente": "U", "capital": "0", "regiao": "BR", "uf": null, "esfera": "U", "exercicio": 2024, "populacao": 1, "cnpj": "00000000000100"}], "hasMore": false}')) do
      expect_error(:upstream, "C-ERR-2") { BrasilInterface::Siconfi.list_entities }
    end
    with_reply(ok('{"items": [{"exercicio": 2024}], "hasMore": false}')) do
      expect_error(:upstream, "C-ERR-2") { BrasilInterface::Siconfi.get_rreo(rreo(annex: "RREO-Anexo 01")) }
    end
    with_reply(ok('{"items": [{"exercicio": 2024}], "hasMore": false}')) do
      expect_error(:upstream, "C-ERR-2") { BrasilInterface::Siconfi.get_rgf(rgf(power: "e", annex: "RGF-Anexo 01")) }
    end
    with_reply(ok('{"items": [{"exercicio": 2023}], "hasMore": false}')) do
      expect_error(:upstream, "C-ERR-2") { BrasilInterface::Siconfi.get_dca(dca(annex: "DCA-Anexo I-AB")) }
    end
  end
end
