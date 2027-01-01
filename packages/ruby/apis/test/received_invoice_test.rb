# frozen_string_literal: true

require_relative "received_invoice_support"
require "open3"
require "rbconfig"
require "tmpdir"

# receivedInvoice in Ruby alone: the wire, the TLS, the way of the key, and what stays hidden. What every language must
# answer alike is in ReceivedInvoiceCasesTest.
class ReceivedInvoiceTest < Minitest::Test
  include ReceivedInvoiceSupport

  Xml = BrasilInterface::Apis::Xml
  Documents = BrasilInterface::Apis::ReceivedDocuments
  MIB = 1024 * 1024
  PROXIES = %w[HTTPS_PROXY https_proxy HTTP_PROXY http_proxy ALL_PROXY all_proxy].freeze
  # One call in a new process: it prints the last NSU, or the kind of the error.
  CALL = <<~RUBY
    require "brasil_interface/apis"
    begin
      print BrasilInterface::ReceivedInvoice.list_since(certificate_pem: ARGV[0], private_key_pem: ARGV[1],
        tax_id: "12ABC34501DE35", server_ca_pem: ARGV[2], base_url: ARGV[3]).last_nsu
    rescue BrasilInterface::ApiError => e
      print e.kind
    end
  RUBY

  def setup
    @server = ReceivedInvoiceSupport.server
    @server.reply(empty_page)
  end

  def teardown
    @server.stop
  end

  def empty_page
    text_of("text" => "empty")
  end

  def seconds
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
  end

  # ---- the TLS

  # Neither gets a request (receivedInvoice.R1).
  def test_refuses_a_server_of_another_root
    another = InventedCertificates.issue("Another CA").first.to_pem
    assert_unanswered("network") { call({}, @server.base_url, {"serverCaPem" => another}) }

    assert_empty @server.requests
  end

  def test_refuses_a_server_of_another_host
    @server.stop
    @server = ReceivedInvoiceSupport.server(PAIRS[:server_of_another_host])
    assert_unanswered("network") { call }

    assert_empty @server.requests
  end

  # What one call prints in a new process, on either output. Bundler, which may warn, stays out.
  def in_another_process(root, environment)
    company = PEMS["company"] + PEMS["middle"]
    load = $LOAD_PATH.flat_map { |path| ["-I", path] }
    Open3.capture2e({"RUBYOPT" => nil, "BUNDLER_SETUP" => nil, **environment}, RbConfig.ruby, *load, "-e", CALL, "--", company, PEMS["companyKey"], root, @server.base_url).first
  end

  # The roots of the platform do not count for the fake server (receivedInvoice.R1).
  def test_trusts_the_one_root_alone
    Dir.mktmpdir do |folder|
      File.write("#{folder}/roots.pem", PEMS["serverRoot"])
      another = InventedCertificates.issue("Another CA").first.to_pem

      assert_equal "network", in_another_process(another, {"SSL_CERT_FILE" => "#{folder}/roots.pem"})
      assert_empty @server.requests
    end
  end

  # A machine may allow an older TLS, and the call does not (receivedInvoice.R1).
  def test_takes_no_tls_under_12
    @server.stop
    @server = ReceivedInvoiceSupport.server(old: true)
    @server.reply(empty_page)
    Dir.mktmpdir do |folder|
      File.write("#{folder}/openssl.cnf", <<~CONF)
        openssl_conf = a
        [a]
        ssl_conf = b
        [b]
        system_default = c
        [c]
        MinProtocol = TLSv1
        CipherString = ALL:@SECLEVEL=0
      CONF

      assert_equal "network", in_another_process(PEMS["serverRoot"], {"OPENSSL_CONF" => "#{folder}/openssl.cnf"})
      assert_empty @server.requests
    end
  end

  # No log, no file, and no secret of the TLS (receivedInvoice.R10).
  def test_writes_nothing
    Dir.mktmpdir do |folder|
      printed = in_another_process(PEMS["serverRoot"], {"SSLKEYLOGFILE" => "#{folder}/secrets", "TMPDIR" => folder})

      assert_equal "000000000000007", printed
      assert_empty Dir.children(folder)
    end
  end

  # ---- the certificate and the key

  def test_refuses_a_certificate_that_cannot_be_read
    # The point of the key is not on the curve: its first byte says 04, and 09 is no form of a point.
    refuses("certificatePem", InventedCertificates.damaged(PAIRS[:company].first.to_der, "03420004", "03420009"))
    # OpenSSL would ask for its password on the terminal.
    encrypted = "Proc-Type: 4,ENCRYPTED\nDEK-Info: AES-256-CBC,00112233445566778899AABBCCDDEEFF\n\n"
    refuses("certificatePem", PEMS["company"].lines.insert(1, encrypted).join)
    refuses("certificatePem", PEMS["company"].encode("UTF-16LE"))
    refuses("certificatePem", nil)
  end

  # The one of the company is good (receivedInvoice.R2).
  def test_refuses_a_chain_with_a_weak_key
    weak = InventedCertificates.issue("Invented Weak CA", PAIRS[:root], key: OpenSSL::PKey::RSA.new(1024))
    company, key = InventedCertificates.issue(COMPANY, weak)
    error = failure { call("request" => {"certificatePem" => company.to_pem + weak.first.to_pem, "privateKeyPem" => key.private_to_pem}) }

    assert_refused({"kind" => "invalid_argument", "rule" => "receivedInvoice.R2", "field" => "certificatePem"}, error)
    assert_empty @server.requests
  end

  # The gem does not write this one, but it reads it.
  def old_pem_with_an_empty_password(key)
    cipher = OpenSSL::Cipher.new("aes-256-cbc").encrypt
    iv = cipher.random_iv
    cipher.pkcs5_keyivgen("", iv[0, 8], 1, "MD5")
    cipher.iv = iv
    header = "Proc-Type: 4,ENCRYPTED\nDEK-Info: AES-256-CBC,#{iv.unpack1("H*").upcase}\n\n"
    locked = InventedCertificates.pem_of("EC PRIVATE KEY", cipher.update(key.to_der) + cipher.final).sub("\n", "\n#{header}")

    assert_equal key.to_der, OpenSSL::PKey.read(locked, "").to_der
    locked
  end

  def test_refuses_a_key_that_is_encrypted_or_not_private
    key = PAIRS[:company].last
    # An empty password is still one.
    refuses("privateKeyPem", key.private_to_pem("aes-256-cbc", ""))
    refuses("privateKeyPem", key.to_pem(OpenSSL::Cipher.new("aes-256-cbc"), "invented"))
    refuses("privateKeyPem", old_pem_with_an_empty_password(key))
    # An encrypted key with the label of one that is not.
    refuses("privateKeyPem", key.private_to_pem("aes-256-cbc", "").gsub("ENCRYPTED ", ""))
    refuses("privateKeyPem", InventedCertificates.pem_of("PRIVATE KEY", key.public_to_der))
  end

  # openssl writes the name of the holder around the blocks, in any encoding (receivedInvoice.R2).
  def test_ignores_bytes_around_the_blocks
    call("request" => {"certificatePem" => "friendlyName: \xE7\n#{PEMS["company"]}#{PEMS["middle"]}"})

    assert_equal 1, @server.requests.length
  end

  # Ed25519 signs with no digest of its own, and has no class in Ruby.
  def test_takes_another_kind_of_key
    company, key = InventedCertificates.issue(COMPANY, PAIRS[:middle], key: OpenSSL::PKey.generate_key("ED25519"))
    call("request" => {"certificatePem" => company.to_pem + PEMS["middle"], "privateKeyPem" => key.private_to_pem})

    assert_equal [COMPANY], @server.requests.map { |request| request["client"] }
  end

  # ---- the wire

  # Nothing is retried (receivedInvoice.R4).
  def test_a_closed_connection_is_network_with_one_request
    @server.serve(:close)
    assert_unanswered("network") { call }

    assert_equal 1, @server.requests.length
  end

  # What came of the reply is not in the error (receivedInvoice.R10).
  def test_a_reply_cut_short_is_network
    @server.serve(:reply, "HTTP/1.1 200 OK\r\ncontent-length: 99999\r\n\r\n", empty_page)
    assert_unanswered("network") { call }
  end

  def test_a_reply_that_is_not_utf8_is_upstream
    @server.reply(empty_page.sub("motive", "motive \xff"))
    assert_unanswered("upstream") { call }
  end

  # A reply with no end is read up to 16 MiB, not to its end or the time limit (receivedInvoice.R4).
  def test_stops_reading_at_the_limit
    @server.serve(:endless, "HTTP/1.1 200 OK\r\ntransfer-encoding: chunked\r\n\r\n")
    assert_unanswered("upstream") { call }

    assert_includes 16..31, @server.sent
  end

  # A server that says nothing, or a byte now and then, is a timeout, with one request (receivedInvoice.R4).
  def test_the_time_limit_is_for_the_whole_reply
    %i[silent drip].each do |mode|
      @server.serve(mode, "HTTP/1.1 200 OK\r\ncontent-length: 1000\r\n\r\n")
      time = seconds { assert_unanswered("timeout") { call({}, @server.base_url, {"timeout" => 0.5}) } }

      assert_operator time, :<, 5
      assert_equal 1, @server.requests.length
    end
  end

  # The connection goes straight to the address (receivedInvoice.R1).
  def test_sends_the_user_agent_and_takes_no_proxy
    before = ENV.to_h.slice(*PROXIES)
    PROXIES.each { |name| ENV[name] = "http://127.0.0.1:9" }
    call({}, @server.base_url, {"userAgent" => "invented"})

    assert_equal %w[invented text/xml], @server.requests.first["headers"].values_at("user-agent", "accept")
  ensure
    PROXIES.each { |name| ENV[name] = before[name] }
  end

  # Ruby takes no proxy for 127.0.0.1, so this looks at the real address. Nothing is sent: Net::HTTP.start is another one here.
  def test_takes_no_proxy_for_the_real_address
    original = Net::HTTP.method(:start)
    starts = []
    Net::HTTP.define_singleton_method(:start) { |*args, **_options| starts << args and raise IOError }
    assert_unanswered("network") { call({}, nil) }

    assert_equal [["www1.nfe.fazenda.gov.br", 443, nil]], starts
  ensure
    Net::HTTP.define_singleton_method(:start, original)
  end

  # ---- the documents

  # One bad document, as long as it may be, must not stop the others (receivedInvoice.R8).
  def test_reads_a_reply_with_a_long_document
    @server.reply(body_of("text" => "page", "documents" => [{"text" => "", "content" => "QUJD" * 3_000_000}, {"text" => "event"}]))

    assert_equal %i[unreadable event], call.documents.map(&:type)
  end

  # Reading stops at the limit, not at the end of the member (receivedInvoice.R4).
  def test_stops_a_gzip_bomb
    text = "".b

    # Ruby warns about a stream closed before its end.
    assert_silent { assert_nil Documents.member(Zlib.gzip("a" * (64 * MIB)), 0, text) }
    assert_operator text.bytesize, :<, 8 * MIB
  end

  # A key is the whole Id (receivedInvoice.R8).
  def test_an_id_of_two_lines_is_no_key
    key = ALL["base"]["getByKey"]["key"]
    document = {"text" => "invoice", "replace" => [["#{key}\"", "#{key}&#10;x\""]]}
    @server.reply(body_of("text" => "page", "documents" => [document]))

    assert_equal [[:invoice, nil]], call.documents.map { |each| [each.type, each.key] }
  end

  # Another form of the same compression is no gzip (receivedInvoice.R8).
  def test_reads_gzip_alone
    assert_equal "a", Documents.gunzipped(Zlib.gzip("a"))
    assert_nil Documents.gunzipped(Zlib.deflate("a"))
  end

  # Many empty gzip members are one empty text (RFC 1952).
  def test_reads_many_gzip_members
    time = seconds { assert_equal "", Documents.gunzipped(Zlib.gzip("") * 20_000) }

    assert_operator time, :<, 5
  end

  # Each entity is two of the one before: read, they would be a thousand million (receivedInvoice.R5).
  def test_stops_at_a_doctype_before_its_entities
    entities = (1..30).map { |i| %(<!ENTITY % a#{i} "&#37;a#{i - 1};&#37;a#{i - 1};">) }.join
    time = seconds { assert_nil Xml.root_of(%(<!DOCTYPE a [<!ENTITY % a0 "">#{entities}%a30;]><a/>)) }

    assert_operator time, :<, 1
  end

  # REXML has a limit of its own for the text of references, for a DOCTYPE.
  def test_reads_many_references
    assert_equal "é#{"&" * 20_000}", Xml.root_of("<a>é#{"&amp;" * 20_000}</a>").text
  end

  # The limits are counted before the parser (receivedInvoice.R5).
  def test_refuses_hostile_text_in_little_time
    size = 16 * MIB
    texts = ["<", "xmlns ", "<a b='c'>", '"', "'"].map { |piece| "<a>#{piece * (size / piece.length)}" }
    texts << "<#{'"' * 2000}#{" " * 14_700}" * 1000
    time = seconds { assert_empty texts.filter_map { |text| Xml.root_of(text) } }

    assert_operator time, :<, 10
  end

  # REXML hashes the namespace of each attribute that uses it, so a long one takes seconds in each element (receivedInvoice.R5).
  def test_refuses_a_long_namespace_in_little_time
    used = "<b #{(1..990).map { |n| "p:a#{n}=''" }.join(" ")}/>" * 60
    long = "u" * (MIB / 2)
    time = seconds { ["<a xmlns:p='#{long}'>#{used}</a>", "<a>#{used.sub("<b", "<b xmlns:p='#{long * 30}'")}</a>"].each { |text| assert_nil Xml.root_of(text) } }

    assert_operator time, :<, 1
  end

  def test_refuses_a_namespace_over_256_characters
    ["xmlns=", "xmlns:p=", "\nxmlns:unused\t= \n"].product(%w[' "]) do |name, quote|
      assert_nil Xml.root_of("<a #{name}#{quote}#{"é" * 257}#{quote}/>"), name
      refute_nil Xml.root_of("<a #{name}#{quote}#{"é" * 256}#{quote}/>"), name
    end
  end

  # REXML alone takes each of these.
  def test_refuses_what_rexml_lets_through
    ["<a/><b/>", "<a>&nbsp;</a>", "<a b='&nbsp;'/>", "<a>&#xD800;</a>", "<a>&#xFFFFFFFFF;</a>", "<a><b xmlns:x='u'/><x:c/></a>"].each do |text|
      assert_nil Xml.root_of(text), text
    end
  end

  # XML 1.0, 2.11 and 3.3.3: a line break is one space in an attribute, and a reference is read once.
  def test_reads_line_breaks_and_references
    root = Xml.root_of("<a b='x\r\ny&#10;z\t'>1\r2\r\n&#13;&#38;lt;<![CDATA[3\r\n&lt;]]></a>")

    assert_equal ["x y\nz ", "1\n2\n\r&lt;3\n&lt;"], [root.attributes["b"], root.text]
  end

  def test_leaves_the_text_it_reads_alone
    text = "\u{feff}<?xml version='1.0' encoding='ISO-8859-1'?><xml:a>é</xml:a>"
    root = Xml.root_of(text.freeze)

    assert_equal ["é", "http://www.w3.org/XML/1998/namespace"], [root.text, root.namespace]
  end

  # ---- the call

  # A taxId with a typing error is still of a person (receivedInvoice.R10).
  def test_an_error_does_not_show_a_bad_tax_id
    error = failure { call("request" => {"taxId" => "98765432199"}) }

    refute_includes error.full_message, "98765432199"
  end

  # Ruby itself refuses these, so a wrong name never reads from 0 (receivedInvoice.R3, C-OPT-1).
  def test_a_wrong_name_is_an_error_of_ruby
    [{"request" => {"afterNSU" => "1"}}, {"options" => {"verify" => false}}, {"fn" => "getByNsu", "request" => {"afterNsu" => "1"}}].each do |kase|
      error = assert_raises(ArgumentError) { call(kase) }

      assert_empty(HIDDEN.select { |secret| error.full_message.include?(secret) })
    end
    assert_empty @server.requests
  end
end
