# frozen_string_literal: true

require "test_helper"
require_relative "support"
require "brasil_interface/apis"
require "brasil_interface/apis/wire"

class BcbRatesTest < Minitest::Test
  include ApisSupport

  HOME_ROW = '{"Mes":"Out-2026","Modalidade":"Financiamento imobiliário - Prefixado","Posicao":1,"InstituicaoFinanceira":"BANCO EXEMPLO S.A.","TaxaJurosAoMes":0.95,"TaxaJurosAoAno":12.00,"cnpj8":"00000001","anoMes":"2026-10"}'
  DAILY_ROW = '{"InicioPeriodo":"2026-12-01","FimPeriodo":"2026-12-07","codigoSegmento":null,"Segmento":"PESSOA FÍSICA","codigoModalidade":null,"Modalidade":"Cheque especial - Prefixado","Posicao":1,"InstituicaoFinanceira":"BANCO EXEMPLO S.A.","TaxaJurosAoMes":2.5,"TaxaJurosAoAno":34.49,"cnpj8":"00000001"}'

  def test_query_guards
    e1 = assert_raises(BrasilInterface::ApiError) { BrasilInterface::BcbRates.list_home_loan_rates("nope") }
    e2 = assert_raises(BrasilInterface::ApiError) { BrasilInterface::BcbRates.list_daily_rates("nope") }

    assert_equal [:invalid_argument, :invalid_argument], [e1.kind, e2.kind]
  end

  def test_optional_query_fields_may_be_left_out
    home = BrasilInterface::BcbRates::HomeLoanRatesQuery.new(year_month: "2026-10")
    daily = BrasilInterface::BcbRates::DailyRatesQuery.new(start_date: "2026-12-01")

    assert_equal [nil, nil], [home.modality, home.page]
    assert_equal [nil, nil, nil], [daily.segment, daily.modality, daily.page]
  end

  def test_wire_record_passes_non_hash_through
    assert_equal "nope", BrasilInterface::Apis::Wire.record("bcbRates.listHomeLoanRates", BrasilInterface::BcbRates::HomeLoanRatesQuery, "nope")
  end

  def test_home_validation_rejects_bad_inputs
    q = BrasilInterface::BcbRates::HomeLoanRatesQuery
    bad = [
      [q.new(year_month: nil, modality: nil, page: nil), :invalid_input],
      [q.new(year_month: "2026-13", modality: nil, page: nil), :invalid_argument],
      [q.new(year_month: "x" * 257, modality: nil, page: nil), :invalid_argument],
      [q.new(year_month: "   ", modality: nil, page: nil), :invalid_argument],
      [q.new(year_month: "2026-10", modality: "   ", page: nil), :invalid_argument],
      [q.new(year_month: "2026-10", modality: nil, page: 0), :invalid_argument],
      [q.new(year_month: "2026-10", modality: nil, page: 10_000_001), :invalid_argument]
    ]
    kinds = bad.map { |query, _| assert_raises(BrasilInterface::ApiError) { BrasilInterface::BcbRates.list_home_loan_rates(query) }.kind }

    assert_equal bad.map(&:last), kinds
  end

  def test_daily_validation_rejects_bad_inputs
    q = BrasilInterface::BcbRates::DailyRatesQuery
    bad = [
      [q.new(start_date: "not-date", segment: nil, modality: nil, page: nil), :invalid_argument],
      [q.new(start_date: "2026-02-30", segment: nil, modality: nil, page: nil), :invalid_argument],
      [q.new(start_date: "2026-12-01", segment: "   ", modality: nil, page: nil), :invalid_argument],
      [q.new(start_date: "2026-12-01", segment: nil, modality: "   ", page: nil), :invalid_argument],
      [q.new(start_date: "2026-12-01", segment: nil, modality: nil, page: 0), :invalid_argument]
    ]
    kinds = bad.map { |query, _| assert_raises(BrasilInterface::ApiError) { BrasilInterface::BcbRates.list_daily_rates(query) }.kind }

    assert_equal bad.map(&:last), kinds
  end

  def test_not_found_and_bad_shapes
    hq = BrasilInterface::BcbRates::HomeLoanRatesQuery.new(year_month: "2026-10", modality: nil, page: nil)
    dq = BrasilInterface::BcbRates::DailyRatesQuery.new(start_date: "2026-12-01", segment: nil, modality: nil, page: nil)
    err404 = with_reply(Http::Reply.new(status: 404, retry_after: nil, text: "{}")) do
      BrasilInterface::BcbRates.list_home_loan_rates(hq)
    rescue BrasilInterface::ApiError => e
      e
    end
    bad_bodies = ["[]", '{"value":["nope"]}', %({"value":[#{HOME_ROW.sub('"Posicao":1', '"Posicao":-1')}]})]
    kinds = bad_bodies.map do |body|
      with_reply(ok(body)) do
        BrasilInterface::BcbRates.list_home_loan_rates(hq)
      rescue BrasilInterface::ApiError => e
        e.kind
      end
    end
    daily_err = with_reply(ok('{"value":["nope"]}')) do
      BrasilInterface::BcbRates.list_daily_rates(dq)
    rescue BrasilInterface::ApiError => e
      e.kind
    end
    period_err = with_reply(ok('{"value":["nope"]}')) do
      BrasilInterface::BcbRates.list_daily_periods
    rescue BrasilInterface::ApiError => e
      e.kind
    end

    assert_equal [:not_found, :upstream, :upstream, :upstream, :upstream, :upstream], [err404.kind, *kinds, daily_err, period_err]
  end

  def test_lists_home_daily_and_periods
    hq = BrasilInterface::BcbRates::HomeLoanRatesQuery.new(year_month: "2026-10", modality: "Banco's Test", page: 2)
    dq = BrasilInterface::BcbRates::DailyRatesQuery.new(start_date: "2026-12-01", segment: "PESSOA FÍSICA", modality: "Cheque", page: 1)
    h_page = with_reply(ok(%({"value":[#{Array.new(101, HOME_ROW).join(",")}]}))) { BrasilInterface::BcbRates.list_home_loan_rates(hq) }
    d_page = with_reply(ok(%({"value":[#{Array.new(101, DAILY_ROW).join(",")}]}))) { BrasilInterface::BcbRates.list_daily_rates(dq) }
    periods = with_reply(ok('{"value":[{"inicioPeriodo":"2026-12-08","fimPeriodo":"2026-12-14"}]}')) { BrasilInterface::BcbRates.list_daily_periods }

    assert_equal [true, 100, true, 100, "2026-12-08"], [h_page.has_more, h_page.items.length, d_page.has_more, d_page.items.length, periods.first.start_date]
  end
end
