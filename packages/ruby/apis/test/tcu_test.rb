# frozen_string_literal: true

require "test_helper"
require_relative "support"
require "brasil_interface/apis"

# TCU Open Data unit tests covering branches not hit by the shared replay cases.
class ApisTcuTest < Minitest::Test
  include ApisSupport

  RULING = {
    "key" => "ACORDAO-COMPLETO-0000001",
    "tipo" => "ACÓRDÃO",
    "anoAcordao" => "2025",
    "titulo" => "Acórdão 1/2025",
    "numeroAcordao" => "1",
    "numeroAta" => nil,
    "colegiado" => "Plenário",
    "dataSessao" => "01/02/2025",
    "relator" => "Relator Exemplo",
    "situacao" => "OFICIALIZADO",
    "sumario" => nil,
    "urlArquivo" => nil,
    "urlArquivoPdf" => nil,
    "urlAcordao" => nil
  }.freeze

  def test_ruling_shape_and_date_errors_are_upstream
    [
      JSON.generate([RULING.merge("dataSessao" => "2025-02-01")]),
      JSON.generate([RULING.except("sumario")])
    ].each do |body|
      with_reply(ok(body)) do
        error = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Tcu.list_rulings(0, 1) }
        assert_equal :upstream, error.kind
      end
    end
  end

  def test_debarred_shape_errors_are_upstream
    [JSON.generate([{"municipio" => "BRASILIA"}]), JSON.generate([{"tipoRegistro" => "CNPJ"}])].each do |body|
      with_reply(ok(body)) do
        error = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Tcu.list_debarred_companies }
        assert_equal :upstream, error.kind
      end
    end
  end
end
