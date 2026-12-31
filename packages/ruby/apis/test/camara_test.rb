# frozen_string_literal: true

require "json"
require "test_helper"
require_relative "support"
require "brasil_interface/apis"

# The Camara client: malformed payloads, missing keys, and optional object branches.
class ApisCamaraTest < Minitest::Test
  include ApisSupport

  DEPUTY_STATUS = {
    "nome" => "Albuquerque",
    "siglaPartido" => "REPUBLICANOS",
    "siglaUf" => "RR",
    "idLegislatura" => 57,
    "situacao" => "Exercício",
    "email" => "dep@camara.leg.br",
    "urlFoto" => nil,
    "gabinete" => nil
  }.freeze

  DEPUTY = {
    "id" => 220_538,
    "nomeCivil" => "Nome",
    "ultimoStatus" => DEPUTY_STATUS,
    "escolaridade" => nil,
    "ufNascimento" => nil,
    "municipioNascimento" => nil,
    "urlWebsite" => nil
  }.freeze

  BILL = {
    "id" => 2_196_833,
    "siglaTipo" => "PEC",
    "codTipo" => 136,
    "numero" => 45,
    "ano" => 2019,
    "ementa" => "Ementa",
    "dataApresentacao" => nil,
    "descricaoTipo" => nil,
    "ementaDetalhada" => nil,
    "keywords" => nil,
    "statusProposicao" => nil,
    "urlInteiroTeor" => nil
  }.freeze

  def upstream(&)
    error = assert_raises(BrasilInterface::ApiError, &)
    assert_equal :upstream, error.kind
  end

  def test_list_deputies_rejects_bad_shapes
    ["{}", '{"dados":[{}]}', '{"dados":[{"id":0,"nome":"x","siglaPartido":"P","siglaUf":"RR","idLegislatura":57,"urlFoto":null,"email":null}]}'].each do |body|
      with_reply(ok(body)) { upstream { BrasilInterface::Camara.list_deputies("RR") } }
    end
  end

  def test_get_deputy_handles_email_and_null_cabinet_and_bad_shapes
    with_reply(ok(JSON.generate({"dados" => DEPUTY}))) do
      dep = BrasilInterface::Camara.get_deputy(220_538)

      assert_equal "dep@camara.leg.br", dep.email
    end

    bad_status_missing = DEPUTY.merge("ultimoStatus" => nil)
    bad_status_fields = DEPUTY.merge("ultimoStatus" => {"nome" => "x"})
    bad_cab_type = DEPUTY.merge("ultimoStatus" => DEPUTY_STATUS.merge("gabinete" => "bad"))
    missing_cab_key = DEPUTY.merge("ultimoStatus" => DEPUTY_STATUS.except("gabinete"))
    [
      "{}",
      JSON.generate({"dados" => {}}),
      JSON.generate({"dados" => bad_status_missing}),
      JSON.generate({"dados" => bad_status_fields}),
      JSON.generate({"dados" => bad_cab_type}),
      JSON.generate({"dados" => missing_cab_key})
    ].each do |body|
      with_reply(ok(body)) { upstream { BrasilInterface::Camara.get_deputy(220_538) } }
    end
  end

  def test_list_bills_and_get_bill_handle_null_status_and_bad_shapes
    with_reply(ok(JSON.generate({"dados" => BILL}))) do
      bill = BrasilInterface::Camara.get_bill(2_196_833)

      assert_nil bill.status
      assert_nil bill.status_body
    end

    with_reply(ok('{"dados":[{}],"links":[]}')) { upstream { BrasilInterface::Camara.list_bills("PEC", 2023, 1) } }
    bad_proc = BILL.merge("statusProposicao" => {"descricaoSituacao" => "x"})
    with_reply(ok(JSON.generate({"dados" => bad_proc}))) { upstream { BrasilInterface::Camara.get_bill(2_196_833) } }
  end

  def test_list_bills_rejects_non_int_page
    err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Camara.list_bills("PL", 2024, "1") }

    assert_equal :invalid_input, err.kind
    with_reply(ok("{}")) { upstream { BrasilInterface::Camara.list_bills("PEC", 2023, 1) } }
  end
end
