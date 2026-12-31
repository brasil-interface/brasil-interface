# frozen_string_literal: true

require_relative "received_invoice_support"

# The cases of receivedInvoice that every language must answer alike.
class ReceivedInvoiceCasesTest < Minitest::Test
  include ReceivedInvoiceSupport

  SERVER = ReceivedInvoiceSupport.server
  Minitest.after_run { SERVER.stop }

  def setup
    @server = SERVER
  end

  # Bad arguments stop before any request, and good ones send this one (receivedInvoice.R2 to R4).
  ReceivedInvoiceSupport.cases("arguments").each do |kase|
    define_method(:"test_arguments #{kase["id"]}") do
      @server.reply(text_of("text" => "empty"))
      if kase["expect"]["error"]
        assert_refused(kase["expect"]["error"], failure { call(kase) })

        assert_empty @server.requests
      else
        call(kase)
        wire = ALL["request"]
        sent = @server.requests.fetch(0)

        assert_equal 1, @server.requests.length
        assert_equal [wire["method"], wire["path"], wire["body"].sub("{content}", kase["expect"]["sends"]), COMPANY],
          sent.values_at("method", "path", "body", "client")
        assert_equal wire["headers"], sent["headers"].slice(*wire["headers"].keys)
      end
    end
  end

  # The address is one of a closed list (receivedInvoice.R1). Nothing is sent: the transport is another one here.
  ReceivedInvoiceSupport.cases("addresses").each do |kase|
    define_method(:"test_addresses #{kase["id"]}") do
      with_reply(ok(text_of("text" => "empty"))) do |requests|
        if kase["expect"]["error"]
          assert_refused(kase["expect"]["error"], failure { call(kase, nil) })

          assert_empty requests
        else
          call(kase, nil)
          # as with_reply writes them
          url = requests.map { |request| request.delete(" ") }
          tls = ApisSupport::Transport.options[:tls]

          assert_equal [kase["expect"]["url"]], url
          assert_equal [OpenSSL::SSL::VERIFY_PEER, true, :TLS1_2], tls.values_at(:verify_mode, :verify_hostname, :min_version)
          assert_equal !url.first.include?("fazenda.gov.br"), tls.key?(:cert_store)
        end
      end
    end
  end

  # Each reply gives this result or error, with one request (receivedInvoice.R4 to R10).
  ReceivedInvoiceSupport.cases("replies").each do |kase|
    kase["expect"].each do |fn, expected|
      define_method(:"test_replies #{kase["id"]} #{fn}") do
        reply = kase["reply"]
        @server.reply(body_of(reply), reply.fetch("status", 200), reply.fetch("headers", {}))
        run = {"fn" => fn, "request" => kase.fetch("request", {})}
        if expected["error"]
          assert_refused(expected["error"], failure { call(run) })
        elsif expected["returns"].nil?
          assert_nil call(run)
        else
          assert_equal returns_of(expected["returns"], reply), plain(call(run))
        end

        assert_equal 1, @server.requests.length
      end
    end
  end
end
