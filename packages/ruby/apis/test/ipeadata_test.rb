# frozen_string_literal: true

require "minitest/autorun"
require "socket"
require "brasil_interface/apis"

class IpeadataTest < Minitest::Test
  FULL_META = '{"SERCODIGO":"S","SERNOME":"Name","SERCOMENTARIO":null,' \
              '"SERATUALIZACAO":"2026-01-01T00:00:00Z","BASNOME":"Macro","FNTSIGLA":"IBGE",' \
              '"FNTNOME":"IBGE","FNTURL":"www.ibge.gov.br","PERNOME":"Mensal","UNINOME":"-",' \
              '"MULNOME":null,"SERSTATUS":"A","TEMCODIGO":9,"PAICODIGO":"BRA","SERNUMERICA":false}'

  def serve(body, status = 200)
    seen = []
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new do
      loop do
        socket = server.accept
        line = socket.gets
        seen << line.split[1] if line
        while (header = socket.gets)
          break if header == "\r\n" || header == "\n"
        end
        bytes = body.b
        socket.write("HTTP/1.1 #{status} OK\r\nContent-Type: application/json\r\nContent-Length: #{bytes.bytesize}\r\nConnection: close\r\n\r\n")
        socket.write(bytes)
        socket.close
      end
    rescue IOError, Errno::EBADF
      nil
    end
    yield "http://127.0.0.1:#{server.addr[1]}", seen
  ensure
    server&.close
    thread&.join(1)
  end

  def test_encodes_quotes_and_punctuation
    serve('{"value":[]}') do |base, seen|
      assert_nil BrasilInterface::Ipeadata.get_metadata("A'B*C", base_url: base)
      assert_equal [], BrasilInterface::Ipeadata.get_values("A'B*C", base_url: base)
      assert_equal [
        "/api/odata4/Metadados('A%27%27B%2AC')",
        "/api/odata4/ValoresSerie(SERCODIGO='A%27%27B%2AC')"
      ], seen
    end
  end

  def test_expands_scientific_notation_and_null
    payload = '{"value":[' \
              '{"SERCODIGO":"S","VALDATA":"1979-12-01T00:00:00-02:00","VALVALOR":7.6183E-09,"NIVNOME":"","TERCODIGO":""},' \
              '{"SERCODIGO":"S","VALDATA":"1980-01-01","VALVALOR":1.23e4,"NIVNOME":"","TERCODIGO":""},' \
              '{"SERCODIGO":"S","VALDATA":"1980-02-01","VALVALOR":-0.0,"NIVNOME":"","TERCODIGO":""},' \
              '{"SERCODIGO":"S","VALDATA":"1980-03-01","VALVALOR":null,"NIVNOME":"","TERCODIGO":""},' \
              '{"SERCODIGO":"S","VALDATA":"1980-04-01","VALVALOR":0,"NIVNOME":"","TERCODIGO":""}' \
              "]}"
    serve(payload) do |base, _seen|
      rows = BrasilInterface::Ipeadata.get_values("S", base_url: base)

      assert_equal ["0.0000000076183", "12300", "0", nil, "0"], rows.map(&:value)
    end
  end

  def test_metadata_null_numeric_and_upstream_shapes
    serve(%({"value":[#{FULL_META.sub("false", "null")}]})) do |base, _seen|
      meta = BrasilInterface::Ipeadata.get_metadata("S", base_url: base)

      assert_nil meta.numeric
    end

    [
      [:meta, "[]"],
      [:meta, %({"value":[#{FULL_META.sub("false", '"yes"')}]})],
      [:meta, %({"value":[#{FULL_META.sub('"TEMCODIGO":9', '"TEMCODIGO":1.5')}]})],
      [:meta, %({"value":[#{FULL_META.sub('"TEMCODIGO":9', '"TEMCODIGO":2147483648')}]})],
      [:vals, '{"value":["x"]}'],
      [:vals, '{"value":[{"SERCODIGO":"S","VALDATA":"bad","VALVALOR":1,"NIVNOME":"","TERCODIGO":""}]}'],
      [:vals, '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":"1","NIVNOME":"","TERCODIGO":""}]}']
    ].each do |kind, body|
      serve(body) do |base, _seen|
        err = assert_raises(BrasilInterface::ApiError) do
          if kind == :meta
            BrasilInterface::Ipeadata.get_metadata("S", base_url: base)
          else
            BrasilInterface::Ipeadata.get_values("S", base_url: base)
          end
        end

        assert_equal :upstream, err.kind
      end
    end
  end
end
