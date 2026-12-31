# frozen_string_literal: true

require "test_helper"
require_relative "support"

class AneelTest < Minitest::Test
  include ApisSupport

  def test_rejects_bad_page_before_network
    err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Aneel.list_tariff_flags(0) }
    assert_equal [:invalid_argument, "page"], [err.kind, err.field]
  end

  def test_rejects_non_record_query_before_network
    err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Aneel.search_datasets("energia") }
    assert_equal [:invalid_argument, "query"], [err.kind, err.field]
  end

  def test_rejects_empty_query_before_network
    err = assert_raises(BrasilInterface::ApiError) do
      BrasilInterface::Aneel.search_datasets(BrasilInterface::Aneel::AneelDatasetSearchQuery.new(query: "   "))
    end
    assert_equal :invalid_argument, err.kind
  end

  def test_rejects_bad_query_page_before_network
    err = assert_raises(BrasilInterface::ApiError) do
      BrasilInterface::Aneel.search_datasets(BrasilInterface::Aneel::AneelDatasetSearchQuery.new(query: "energia", page: 0))
    end
    assert_equal [:invalid_argument, "page"], [err.kind, err.field]
  end

  def test_wire_record_passthrough
    assert_equal "raw", BrasilInterface::Apis::Wire.record("fn", BrasilInterface::Aneel::AneelDatasetSearchQuery, "raw")
  end

  def test_rejects_malformed_flag_row_and_dataset_rows
    bad_bodies = [
      '{"success":true,"result":{"total":1,"records":["bad"]}}',
      '{"success":true,"result":{"total":1,"records":[{"_id":"x","DatGeracaoConjuntoDados":"2026-06-01","DatCompetencia":"2026-01-01","NomBandeiraAcionada":"Verde","VlrAdicionalBandeira":",00"}]}}'
    ]
    bad_bodies.each do |body|
      with_reply(ok(body)) do
        err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Aneel.list_tariff_flags(1) }
        assert_equal :upstream, err.kind
      end
    end
  end

  def test_rejects_malformed_dataset_rows_and_org
    bad_bodies = [
      '{"success":true,"result":{"count":1,"results":["bad"]}}',
      '{"success":true,"result":{"count":1,"results":[{"id":"1","name":"a","title":"b","notes":5,"organization":null,"num_resources":0,"metadata_modified":null,"license_title":null}]}}',
      '{"success":true,"result":{"count":1,"results":[{"id":"1","name":"a","title":"b","notes":null,"organization":"bad","num_resources":0,"metadata_modified":null,"license_title":null}]}}',
      '{"success":true,"result":{"count":1,"results":[{"id":"1","name":"a","title":"b","notes":null,"organization":{"title":5},"num_resources":0,"metadata_modified":null,"license_title":null}]}}'
    ]
    bad_bodies.each do |body|
      with_reply(ok(body)) do
        q = BrasilInterface::Aneel::AneelDatasetSearchQuery.new(query: "energia")
        err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Aneel.search_datasets(q) }
        assert_equal :upstream, err.kind
      end
    end
  end

  def test_handles_dataset_404
    q = BrasilInterface::Aneel::AneelDatasetSearchQuery.new(query: "energia")
    with_reply(Http::Reply.new(status: 404, retry_after: nil, text: "{}")) do
      err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Aneel.search_datasets(q) }
      assert_equal :not_found, err.kind
    end
  end

  def test_handles_dataset_missing_keys
    q = BrasilInterface::Aneel::AneelDatasetSearchQuery.new(query: "energia")
    missing = [
      '{"success":true,"result":{"results":[]}}',
      '{"success":true,"result":{"count":1,"results":[{"id":"1","name":"a","title":"b","organization":null,"num_resources":0,"metadata_modified":null,"license_title":null}]}}'
    ]
    missing.each do |body|
      with_reply(ok(body)) do
        err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Aneel.search_datasets(q) }
        assert_equal :upstream, err.kind
      end
    end
  end
end
