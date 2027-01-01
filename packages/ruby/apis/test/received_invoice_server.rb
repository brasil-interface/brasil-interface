# frozen_string_literal: true

require "openssl"
require "socket"

# An invented tax authority over HTTPS on 127.0.0.1. It takes only certificates of one root, and gives the reply a test sets.
class ReceivedInvoiceServer
  attr_reader :base_url, :requests, :sent

  # `own` is the certificate of the server and its key, both invented in this run. An `old` one speaks TLS 1.1
  # alone, which is under the lowest security level that OpenSSL has by itself.
  def initialize(own, client_root, old: false)
    context = OpenSSL::SSL::SSLContext.new
    if old
      context.security_level = 0
      context.ciphers = "ALL:@SECLEVEL=0"
      context.min_version = context.max_version = :TLS1_1
    end
    context.cert, context.key = own
    context.cert_store = OpenSSL::X509::Store.new.add_cert(client_root)
    context.verify_mode = OpenSSL::SSL::VERIFY_PEER | OpenSSL::SSL::VERIFY_FAIL_IF_NO_PEER_CERT
    context.session_id_context = "invented"
    @tcp = TCPServer.new("127.0.0.1", 0)
    @base_url = "https://127.0.0.1:#{@tcp.addr[1]}/"
    @thread = Thread.new { loop { answer(@tcp.accept, context) } }
    reply("")
  end

  def stop
    @thread.kill
    @thread.join
    @tcp.close
  end

  # Forgets the requests, and sets the next replies.
  def reply(body, status = 200, headers = {})
    fields = {"connection" => "close", "content-length" => body.bytesize, **headers}
    serve(:reply, "HTTP/1.1 #{status} X\r\n#{fields.map { |name, value| "#{name}: #{value}\r\n" }.join}\r\n", body)
  end

  # As `reply`, with the whole head, and a way to answer: :reply, :silent, :drip, :endless, or :close for none.
  def serve(mode, head = "", body = "")
    @requests = []
    @sent = 0
    @reply = [mode, head, body]
  end

  private

  def answer(tcp, context)
    socket = OpenSSL::SSL::SSLSocket.new(tcp, context)
    socket.accept
    method, path = socket.gets.to_s.split
    headers = {}
    while (line = socket.gets) && line != "\r\n"
      name, value = line.chomp.split(": ", 2)
      headers[name.downcase] = value
    end
    body = socket.read(headers["content-length"].to_i)
    client = socket.peer_cert.subject.to_a.assoc("CN")[1]
    @requests << {"method" => method, "path" => path, "headers" => headers, "body" => body, "client" => client} if method
    send_reply(socket, *@reply)
  rescue OpenSSL::SSL::SSLError, SystemCallError
    nil # the client left, or it is not the one of the root
  ensure
    tcp.close
  end

  def send_reply(socket, mode, head, body)
    case mode
    when :reply then socket.write(head, body)
    when :silent then socket.read(1) # until the client leaves
    when :drip
      socket.write(head)
      loop { socket.write(" ") && sleep(0.05) }
    when :endless
      socket.write(head)
      64.times do
        socket.write("100000\r\n", " " * 0x100000, "\r\n")
        @sent += 1
      end
    end
  end
end
