# frozen_string_literal: true

# A program that changes a setting of OpenSSL, then asks invented servers for the invoices of a company. Prints a line for
# each server: its name, the outcome and the requests that came to it. Run by received_invoice_check_test.rb.
require "json"
require_relative "invented_certificates"
require_relative "received_invoice_server"

made = InventedCertificates
root = made.issue("Invented CA")
stranger = made.issue("Stranger CA")
client_root = made.issue("Invented Company CA")
certificate, key = made.issue("EMPRESA INVENTADA:12ABC34501DE35", client_root)
good = made.issue("Invented Server", root, host: "127.0.0.1")
# Made before the change, which must not touch them.
servers = {
  "good" => ReceivedInvoiceServer.new(good, client_root.first),
  "untrusted" => ReceivedInvoiceServer.new(made.issue("Invented Server", stranger, host: "127.0.0.1"), client_root.first),
  "other_host" => ReceivedInvoiceServer.new(made.issue("Invented Server", root, host: "127.0.0.2"), client_root.first),
  "old" => ReceivedInvoiceServer.new(good, client_root.first, old: true)
}

defaults = OpenSSL::SSL::SSLContext::DEFAULT_PARAMS
case ARGV.fetch(0)
when "mode_constant"
  OpenSSL::SSL.send(:remove_const, :VERIFY_PEER)
  OpenSSL::SSL::VERIFY_PEER = OpenSSL::SSL::VERIFY_NONE
when "mode" then defaults[:verify_mode] = OpenSSL::SSL::VERIFY_NONE
when "hostname" then defaults[:verify_hostname] = false
when "callback" then defaults[:verify_callback] = ->(*) { true }
when "version" then defaults.update(min_version: :TLS1_1, ciphers: "ALL:@SECLEVEL=0")
when "store" then OpenSSL::SSL::SSLContext::DEFAULT_CERT_STORE.add_cert(stranger.first)
end
# After the change: a constant that the library reads when it loads would be the changed one.
require "brasil_interface/apis"

cases = JSON.parse(File.read(File.expand_path("../../../../spec/domains/receivedInvoice/cases.json", __dir__)))
servers.each do |name, server|
  server.reply(cases["texts"]["empty"])
  outcome = begin
    BrasilInterface::ReceivedInvoice.list_since(after_nsu: "0", tax_id: "12ABC34501DE35", certificate_pem: certificate.to_pem,
      private_key_pem: key.private_to_pem, base_url: server.base_url, server_ca_pem: root.first.to_pem).class
  rescue BrasilInterface::ApiError => e
    e.kind
  end
  puts "#{name} #{outcome} #{server.requests.length}"
end
