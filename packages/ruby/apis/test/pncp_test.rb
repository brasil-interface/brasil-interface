# frozen_string_literal: true

require "test_helper"
require "brasil_interface/apis"
require_relative "support"

class PncpTest < Minitest::Test
  include ApisSupport

  SAMPLE_TENDER = {
    "numeroControlePNCP" => "11222333000181-1-000001/2026",
    "numeroCompra" => "PE-001",
    "anoCompra" => 2026,
    "processo" => "PROC-001/2026",
    "situacaoCompraNome" => "Divulgada no PNCP",
    "orgaoEntidade" => {"cnpj" => "11222333000181", "razaoSocial" => "PREFEITURA EXEMPLO"},
    "unidadeOrgao" => {"municipioNome" => "Vila Exemplo", "nomeUnidade" => "SECRETARIA EXEMPLO", "ufSigla" => "SP"},
    "modalidadeId" => 6,
    "modalidadeNome" => "Pregão - Eletrônico",
    "objetoCompra" => "Material.",
    "valorTotalEstimado" => 125.5,
    "dataPublicacaoPncp" => "2026-12-01T09:00:00"
  }.freeze

  def test_the_page_of_a_query_may_be_left_out
    assert_nil BrasilInterface::Pncp::TenderQuery.new(start_date: "2026-12-01", end_date: "2026-12-02", modality: 6).page
  end

  def test_list_tenders_validation
    bad = [
      [nil, :invalid_argument],
      [BrasilInterface::Pncp::TenderQuery.new(start_date: 123, end_date: "2026-12-02", modality: 6, page: nil), :invalid_argument],
      [BrasilInterface::Pncp::TenderQuery.new(start_date: "bad", end_date: "2026-12-02", modality: 6, page: nil), :invalid_input],
      [BrasilInterface::Pncp::TenderQuery.new(start_date: "2026-02-30", end_date: "2026-03-01", modality: 6, page: nil), :invalid_input],
      [BrasilInterface::Pncp::TenderQuery.new(start_date: "2026-12-05", end_date: "2026-12-01", modality: 6, page: nil), :invalid_argument],
      [BrasilInterface::Pncp::TenderQuery.new(start_date: "2026-12-01", end_date: "2026-12-02", modality: 0, page: nil), :invalid_argument],
      [BrasilInterface::Pncp::TenderQuery.new(start_date: "2026-12-01", end_date: "2026-12-02", modality: 6, page: 0), :invalid_argument]
    ]
    bad.each do |query, kind|
      err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Pncp.list_tenders(query) }
      assert_equal kind, err.kind
    end
  end

  def test_list_tenders_upstream_edge_cases
    query = BrasilInterface::Pncp::TenderQuery.new(start_date: "2026-12-01", end_date: "2026-12-02", modality: 6, page: nil)
    bad_bodies = [
      {"data" => ["not-a-hash"], "paginasRestantes" => 0},
      {"data" => [SAMPLE_TENDER]},
      {"data" => [SAMPLE_TENDER.merge("anoCompra" => "2026")], "paginasRestantes" => 0},
      {"data" => [SAMPLE_TENDER.merge("anoCompra" => 1.5)], "paginasRestantes" => 0},
      {"data" => [SAMPLE_TENDER.merge("anoCompra" => 9_007_199_254_740_993)], "paginasRestantes" => 0},
      {"data" => [SAMPLE_TENDER], "numeroPagina" => 1}
    ]
    bad_bodies.each do |body|
      with_reply(ok(JSON.generate(body))) do
        err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Pncp.list_tenders(query) }
        assert_equal :upstream, err.kind
      end
    end

    with_reply(ok(JSON.generate({"data" => [SAMPLE_TENDER], "numeroPagina" => 2, "totalPaginas" => 2}))) do
      page = BrasilInterface::Pncp.list_tenders(query)

      refute page.has_more
    end
  end

  def test_get_organ_validation
    [
      ["1" * 257, :invalid_argument],
      ["123", :invalid_argument],
      [123, :invalid_input]
    ].each do |cnpj, kind|
      err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Pncp.get_organ(cnpj) }
      assert_equal kind, err.kind
    end
  end

  def test_get_organ_invalid_json
    with_reply(ok("not-json")) do
      err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Pncp.get_organ("11222333000181") }
      assert_equal :upstream, err.kind
    end
  end

  def test_get_organ_bad_shape
    with_reply(ok(JSON.generate({"cnpj" => "11222333000181", "razaoSocial" => "X", "statusAtivo" => "yes", "validado" => true}))) do
      err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Pncp.get_organ("11222333000181") }
      assert_equal :upstream, err.kind
    end
  end

  def test_get_organ_optionals
    with_reply(ok(JSON.generate({"cnpj" => "11222333000181", "razaoSocial" => "X", "statusAtivo" => true, "validado" => false}))) do
      organ = BrasilInterface::Pncp.get_organ("11222333000181")

      assert_equal [nil, true, false], [organ.trade_name, organ.active, organ.validated]
    end
  end

  def test_wire_record
    assert_equal "raw", BrasilInterface::Apis::Wire.record("pncp.listTenders", BrasilInterface::Pncp::TenderQuery, "raw")
    err = assert_raises(BrasilInterface::ApiError) do
      BrasilInterface::Apis::Wire.record("pncp.listTenders", BrasilInterface::Pncp::TenderQuery, {"extra" => 1})
    end
    assert_equal :invalid_argument, err.kind
  end
end
