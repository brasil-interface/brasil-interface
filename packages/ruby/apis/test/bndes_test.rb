# frozen_string_literal: true

require "test_helper"
require_relative "support"
require "brasil_interface/apis"

class BndesTest < Minitest::Test
  include ApisSupport

  def test_the_page_of_a_query_may_be_left_out
    assert_nil BrasilInterface::Bndes::BndesDatasetSearchQuery.new(query: "x").page
  end

  def test_non_record_query_is_invalid_argument
    err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Bndes.search_datasets("bad") }
    assert_equal [:invalid_argument, "query", "bndes.R1"], [err.kind, err.field, err.rule]
  end

  def test_bad_page_is_invalid_argument
    err = assert_raises(BrasilInterface::ApiError) do
      BrasilInterface::Bndes.search_datasets(BrasilInterface::Bndes::BndesDatasetSearchQuery.new(query: "a", page: 0))
    end
    assert_equal [:invalid_argument, "page", "bndes.R1"], [err.kind, err.field, err.rule]
  end

  def test_invalid_utf8_query_is_invalid_argument
    err = assert_raises(BrasilInterface::ApiError) do
      BrasilInterface::Bndes.search_datasets(BrasilInterface::Bndes::BndesDatasetSearchQuery.new(query: "\xff", page: nil))
    end
    assert_equal [:invalid_argument, "query", "bndes.R1"], [err.kind, err.field, err.rule]
  end

  def test_invalid_utf8_name_is_invalid_input
    err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Bndes.get_dataset("\xff") }
    assert_equal [:invalid_input, "name", "bndes.R2"], [err.kind, err.field, err.rule]
  end

  def test_malformed_search_shapes_are_upstream
    bad_bodies = [
      '{"success":true,"result":{"count":"bad","results":[]}}',
      '{"success":true,"result":{"count":1,"results":[{"id":"1","name":"n","title":"t","url":"","organization":null,"metadata_modified":null,"num_resources":0}]}}',
      '{"success":true,"result":{"count":1,"results":[{"id":"1","name":"n","title":"t","notes":1,"url":"","organization":null,"metadata_modified":null,"num_resources":0}]}}',
      '{"success":true,"result":{"count":1,"results":[{"id":"1","name":"n","title":"t","notes":null,"url":"","metadata_modified":null,"num_resources":0}]}}',
      '{"success":true,"result":{"count":1,"results":[{"id":"1","name":"n","title":"t","notes":null,"url":"","organization":1,"metadata_modified":null,"num_resources":0}]}}',
      '{"success":true,"result":{"count":1,"results":[{"id":"1","name":"n","title":"t","notes":null,"url":"","organization":null,"metadata_modified":null}]}}'
    ]
    bad_bodies.each do |body|
      with_reply(ok(body)) do
        err = assert_raises(BrasilInterface::ApiError) do
          BrasilInterface::Bndes.search_datasets(BrasilInterface::Bndes::BndesDatasetSearchQuery.new(query: "a", page: nil))
        end
        assert_equal :upstream, err.kind
      end
    end
  end

  def test_malformed_resource_size_is_upstream
    body = '{"success":true,"result":{"id":"1","name":"n","title":"t","notes":null,"url":"","organization":null,"license_title":null,"metadata_modified":null,"tags":[],"resources":[{"id":"r","name":"n","format":"CSV","url":"","description":null,"last_modified":null}]}}'
    with_reply(ok(body)) do
      err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Bndes.get_dataset("n") }
      assert_equal :upstream, err.kind
    end
  end
end
