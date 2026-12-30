# frozen_string_literal: true

require "test_helper"
require_relative "support"
require "brasil_interface/apis"

# The SICONFI client: validation, option, pagination and shape paths not covered by replay fixtures.
class ApisSiconfiTest < Minitest::Test
  include ApisSupport

  def expect_error(kind, rule)
    error = assert_raises(BrasilInterface::ApiError) { yield }
    assert_equal [kind, rule], [error.kind, error.rule]
  end

  def test_validation_and_option_errors
    expect_error(:invalid_input, "siconfi.R4") { BrasilInterface::Siconfi.get_rreo("x", 1, 35) }
    expect_error(:invalid_argument, "siconfi.R4") { BrasilInterface::Siconfi.get_rreo(2024, 1, 35, statement_type: "bad") }
    expect_error(:invalid_argument, "siconfi.R4") { BrasilInterface::Apis::REGISTRY["siconfi.getRreo"][0].call([2024, 1, 35], {statement_type: "bad"}) }
    expect_error(:invalid_argument, "siconfi.R7") { BrasilInterface::Siconfi.get_rreo(2024, 1, 35, annex: "a" * 257) }
    expect_error(:invalid_argument, "siconfi.R7") { BrasilInterface::Siconfi.get_rreo(2024, 1, 35, annex: "a\xED\xA0\x80") }
    expect_error(:invalid_argument, "siconfi.R7") { BrasilInterface::Siconfi.get_rreo(2024, 1, 35, annex: "   ") }
    expect_error(:invalid_argument, "siconfi.R5") { BrasilInterface::Siconfi.get_rgf(2024, 1, 35, "E" * 257) }
    expect_error(:invalid_input, "siconfi.R5") { BrasilInterface::Siconfi.get_rgf(2024, 1, 35, "E\xED\xA0\x80") }
    expect_error(:invalid_argument, "siconfi.R5") { BrasilInterface::Siconfi.get_rgf(2024, 1, 35, "EE") }
    expect_error(:invalid_argument, "siconfi.R5") { BrasilInterface::Siconfi.get_rgf(2024, 3, 35, "E", periodicity: :semestral) }
    expect_error(:invalid_argument, "siconfi.R5") { BrasilInterface::Siconfi.get_rgf(2024, 1, 35, "E", periodicity: :bad) }
    expect_error(:invalid_argument, "siconfi.R5") { BrasilInterface::Siconfi.get_rgf(2024, 1, 35, "E", statement_type: :bad) }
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
      expect_error(:upstream, "C-ERR-2") { BrasilInterface::Siconfi.get_rreo(2024, 1, 35, annex: "RREO-Anexo 01") }
    end
    with_reply(ok('{"items": [{"exercicio": 2024}], "hasMore": false}')) do
      expect_error(:upstream, "C-ERR-2") { BrasilInterface::Siconfi.get_rgf(2024, 1, 35, "e", annex: "RGF-Anexo 01") }
    end
    with_reply(ok('{"items": [{"exercicio": 2023}], "hasMore": false}')) do
      expect_error(:upstream, "C-ERR-2") { BrasilInterface::Siconfi.get_dca(2023, 35, annex: "DCA-Anexo I-AB") }
    end
  end
end
