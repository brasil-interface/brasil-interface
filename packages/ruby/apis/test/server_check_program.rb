# frozen_string_literal: true

# A program that changes a setting of OpenSSL, then sends two requests to a server with the asked certificate: one with a
# secret and one without. Prints the outcome of each, and how many requests the server had by then. Run by
# server_check_test.rb.
require "openssl"
require "socket"
require_relative "invented_certificates"

Context = OpenSSL::SSL::SSLContext
setting, certificate = ARGV

root = InventedCertificates.issue("Invented CA")
Context::DEFAULT_CERT_STORE.add_cert(root.first)
shown = {
  "untrusted" => -> { InventedCertificates.issue("Invented Server", host: "127.0.0.1") },
  "other_host" => -> { InventedCertificates.issue("Invented Server", root, host: "127.0.0.2") },
  "good" => -> { InventedCertificates.issue("Invented Server", root, host: "127.0.0.1") }
}.fetch(certificate).call

tcp = TCPServer.new("127.0.0.1", 0)
context = Context.new
context.add_certificate(*shown)
requests = 0
Thread.new do
  loop do
    socket = OpenSSL::SSL::SSLSocket.new(tcp.accept, context)
    socket.sync_close = true
    socket.accept
    next socket.close unless socket.gets

    requests += 1
    socket.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}")
    socket.close
  rescue SystemCallError, OpenSSL::SSL::SSLError
    nil # the client refused the certificate
  end
end

case setting
when "mode"
  OpenSSL::SSL.send(:remove_const, :VERIFY_PEER)
  OpenSSL::SSL::VERIFY_PEER = OpenSSL::SSL::VERIFY_NONE
when "hostname" then Context::DEFAULT_PARAMS[:verify_hostname] = false
when "callback" then Context::DEFAULT_PARAMS[:verify_callback] = ->(*) { true }
end

# Loaded after the change, so a constant that the library read instead of the number 1 would have the changed value.
require "brasil_interface/apis"

Http = BrasilInterface::Apis::Http
client = Http.client("f", "https://127.0.0.1:#{tcp.addr[1]}")
puts([true, false].flat_map do |secret|
  outcome = begin
    Http.fetch(client, "/token", secret:).status
  rescue BrasilInterface::ApiError => e
    e.kind
  end
  [outcome, requests]
end.join(" "))
