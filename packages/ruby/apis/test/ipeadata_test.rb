# frozen_string_literal: true

require "minitest/autorun"
require "socket"
require "brasil_interface/apis"

class IpeadataTest < Minitest::Test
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
              '{"SERCODIGO":"S","VALDATA":"1980-03-01","VALVALOR":null,"NIVNOME":"","TERCODIGO":""}' \
              "]}"
    serve(payload) do |base, _seen|
      rows = BrasilInterface::Ipeadata.get_values("S", base_url: base)

      assert_equal ["0.0000000076183", "12300", "0", nil], rows.map(&:value)
    end
  end
end
