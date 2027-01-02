# frozen_string_literal: true

require "test_helper"
require "brasil_interface/apis"
require "socket"

# The size limit of a reply's headers, and of the chunk-size and trailer lines of its body, against a local socket that
# sends raw replies.
class ApisHeadLimitTest < Minitest::Test
  Http = BrasilInterface::Apis::Http
  LIMIT = 262_144 # 256 KiB: the status line, all headers and the interim replies
  STATUS = "HTTP/1.1 200 OK\r\n"
  REST = "Content-Length: 2\r\nConnection: close\r\n\r\n"
  INTERIM = "HTTP/1.1 103 Early Hints\r\nX-Fill: #{"a" * 1000}\r\n\r\n".freeze

  # One try against a server that writes `pieces` and stops when the client closes. Gives the reply, or the
  # error, and the bytes the server could write.
  def try(pieces)
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new { serve(server.accept, pieces) }
    client = Http.client("f.id", "http://127.0.0.1:#{server.addr[1]}", timeout: 5)
    result = begin
      Http.fetch(client, "/x")
    rescue BrasilInterface::ApiError => e
      e
    end
    [result, thread.value]
  ensure
    server&.close
  end

  def serve(socket, pieces)
    nil until [nil, "\r\n"].include?(socket.gets)
    pieces.sum { |piece| socket.write(piece) }
  rescue Errno::EPIPE, Errno::ECONNRESET
    :closed
  ensure
    socket.close
  end

  # Three header blocks of exactly `size` bytes: one long line, many lines, and many interim replies.
  def heads(size)
    {"one line" => STATUS, "many lines" => STATUS + ("X-Fill: aaaaaaaa\r\n" * 10_000),
     "interim replies" => (INTERIM * 200) + STATUS}.transform_values do |start|
      "#{start}X-Last: #{"a" * (size - start.bytesize - REST.bytesize - 10)}\r\n#{REST}"
    end
  end

  def test_a_header_block_of_exactly_256_kib_is_read
    heads(LIMIT).each do |name, head|
      reply, = try([head, "[]"])

      assert_equal LIMIT, head.bytesize
      assert_equal [200, "[]"], [reply.status, reply.text], name
    end
  end

  def test_a_header_block_one_byte_over_256_kib_is_network
    heads(LIMIT + 1).each do |name, head|
      error, = try([head, "[]"])

      assert_equal [:network, "f.id"], [error.kind, error.function], name
    end
  end

  # The server would send 16 MiB, far more than the socket buffers hold, and sees the connection close.
  def test_reading_stops_and_the_connection_closes_inside_a_line_that_does_not_end
    error, sent = try([STATUS + "X-Fill: "] + (["a" * 65_536] * 256))

    assert_equal :network, error.kind
    assert_equal :closed, sent
  end

  def test_the_limit_does_not_count_the_body
    body = "a" * (LIMIT * 2)
    reply, = try(["#{STATUS}Content-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n", body])

    assert_equal body, reply.text
  end

  CHUNKED = "#{STATUS}Transfer-Encoding: chunked\r\nConnection: close\r\n\r\n".freeze

  # Chunked bodies of "[]" with `size` bytes in one chunk-size line, in one trailer line or in many trailer lines.
  def chunked(size)
    {"chunk-size line" => "1\r\n[\r\n1;x=#{"a" * (size - 6)}\r\n]\r\n0\r\n\r\n",
     "trailer line" => "2\r\n[]\r\n0\r\nX-Fill: #{"a" * (size - 10)}\r\n\r\n",
     "many trailer lines" => "2\r\n[]\r\n0\r\n#{"X-Fill: aaaaaa\r\n" * (size / 16)}\r\n"}
  end

  # The bytes read ahead with the last piece of the body are not counted, so the edge is up to 16 KiB wide.
  def test_chunk_size_and_trailer_lines_have_the_same_limit
    chunked(LIMIT - 1024).each do |name, body|
      reply, = try([CHUNKED, body])

      assert_equal "[]", reply.text, name
    end
    chunked(LIMIT + 17_408).each do |name, body|
      error, = try([CHUNKED, body])

      assert_equal [:network, "f.id"], [error.kind, error.function], name
    end
  end

  def test_reading_stops_inside_a_chunk_size_line_that_does_not_end
    error, sent = try(["#{CHUNKED}2;x="] + (["a" * 65_536] * 256))

    assert_equal :network, error.kind
    assert_equal :closed, sent
  end

  def test_the_limit_does_not_add_up_over_the_chunks_of_a_body
    body = "a" * 100_000
    reply, = try([CHUNKED, "1;x=aaaa\r\na\r\n" * body.size, "0\r\n\r\n"])

    assert_equal body, reply.text
  end

  # A test stub of Net::HTTP that never connects has no socket.
  def test_a_stubbed_http_without_a_socket_gives_its_reply
    http = Net::HTTP.new("127.0.0.1")
    http.define_singleton_method(:request) { |_request, &read| read.call(Net::HTTPInternalServerError.new("1.1", "500", "")) }

    assert_equal 500, Http.fetch_reply(http, nil, "f").status
  end
end
