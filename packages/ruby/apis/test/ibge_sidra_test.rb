# frozen_string_literal: true

require "minitest/autorun"
require "socket"
require "brasil_interface/apis"

class IbgeSidraTest < Minitest::Test
  HEADER = '{"NC":"Nível Territorial (Código)","V":"Valor"}'
  DIMS = '"D1C":"1","D1N":"B","D2C":"2","D2N":"V","D3C":"2023","D3N":"2023"'

  def valid
    BrasilInterface::IbgeSidra::SidraQuery.new(
      table: "1612", territory_level: "1", territory: "all", variable: "214", period: "2023",
      classifications: nil
    )
  end

  def serve_once(status, body)
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    thread = Thread.new do
      sock = server.accept
      sock.readpartial(4096)
      sock.write("HTTP/1.1 #{status} OK\r\nContent-Type: application/json\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
      sock.close
    ensure
      server.close
    end
    ["http://127.0.0.1:#{port}", thread]
  end

  def test_rejects_non_query
    err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::IbgeSidra.query("bad") }
    passthrough = BrasilInterface::Apis::Wire.record("ibgeSidra.query", BrasilInterface::IbgeSidra::SidraQuery, "bad")

    assert_equal [:invalid_argument, "query", "bad"], [err.kind, err.field, passthrough]
  end

  def test_rejects_bad_fields
    too_many = Array.new(11) { |i| BrasilInterface::IbgeSidra::SidraClassificationFilter.new(id: (i + 1).to_s, categories: "all") }
    got = [
      [valid.with(table: 123), "table"],
      [valid.with(table: "1" * 257), "table"],
      [valid.with(table: "  "), "table"],
      [valid.with(table: "abc"), "table"],
      [valid.with(classifications: "bad"), "classifications"],
      [valid.with(classifications: too_many), "classifications"],
      [valid.with(classifications: ["bad"]), "classifications"],
      [valid.with(classifications: [{"id" => "81", "categories" => "all", "extra" => "x"}]), "extra"],
      [valid.with(classifications: [BrasilInterface::IbgeSidra::SidraClassificationFilter.new(id: "x", categories: "all")]), "id"]
    ].map do |q, want|
      e = assert_raises(BrasilInterface::ApiError) { BrasilInterface::IbgeSidra.query(q) }
      [e.kind, e.field, want]
    end

    assert_equal got.map { |_, _, want| [:invalid_argument, want] }, got.map { |k, f, _| [k, f] }
  end

  def test_rejects_bad_upstream_shapes
    bodies = [
      "{}",
      '[{"NC":"Nível Territorial (Código)","V":"Valor","D4N":123}]',
      "[#{HEADER},1]",
      "[#{HEADER},{\"NC\":\"1\",\"NN\":\"B\",\"V\":\"a\",#{DIMS}}]",
      "[#{HEADER},{\"NC\":\"1\",\"NN\":\"B\",\"V\":\"AB\",#{DIMS}}]",
      "[#{HEADER},{\"NC\":1,\"NN\":\"B\",\"V\":\"1\",#{DIMS}}]",
      "[#{HEADER},{\"NC\":\"1\",\"NN\":\"B\",\"MC\":1,\"V\":\"1\",#{DIMS}}]"
    ]
    kinds = bodies.map do |body|
      url, thread = serve_once(200, body)
      e = assert_raises(BrasilInterface::ApiError) { BrasilInterface::IbgeSidra.query(valid, base_url: url) }
      thread.join
      e.kind
    end

    assert_equal Array.new(bodies.size, :upstream), kinds
  end

  def test_returns_multi_classifications_and_maps_404
    body = '[{"NC":"Nível Territorial (Código)","V":"Valor","D10N":"Dez","D4N":"Sexo","D2N":"Var"},' \
           "{\"NC\":\"1\",\"NN\":\"B\",\"V\":\"10.00\",#{DIMS},\"D4C\":\"4\",\"D4N\":\"Homens\",\"D10C\":\"1\",\"D10N\":\"Um\"}]"
    url, thread = serve_once(200, body)
    filter = BrasilInterface::IbgeSidra::SidraClassificationFilter.new(id: "2", categories: "4")
    rows = BrasilInterface::IbgeSidra.query(valid.with(classifications: [filter]), base_url: url)
    thread.join
    u404, t404 = serve_once(404, "missing")
    err = assert_raises(BrasilInterface::ApiError) { BrasilInterface::IbgeSidra.query(valid, base_url: u404) }
    t404.join

    assert_equal [["Sexo", "Dez"], :not_found], [rows[0].classifications.map(&:classification), err.kind]
  end
end
