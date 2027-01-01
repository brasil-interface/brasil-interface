# frozen_string_literal: true

require "test_helper"
require "json"
require "zlib"
require_relative "support"
require_relative "invented_certificates"
require_relative "received_invoice_server"

# The cases of receivedInvoice that every language must answer alike. `about`, at the top of
# spec/domains/receivedInvoice/cases.json, says how to read them.
module ReceivedInvoiceSupport
  include ApisSupport

  ALL = JSON.parse(File.read(File.expand_path("../../../../spec/domains/receivedInvoice/cases.json", __dir__)))
  # What Ruby can pass. The fields are keywords, so an unknown name and a request that is not there are errors of Ruby itself.
  # OpenSSL does not check the version of a certificate.
  NEEDS = %w[nullField wrongType anyEnvironment refusesWeakKey].freeze
  COMPANY = "EMPRESA INVENTADA:12ABC34501DE35"
  FUNCTIONS = {"listSince" => :list_since, "getByNsu" => :get_by_nsu, "getByKey" => :get_by_key}.freeze

  # The certificates of this run, each with its key, by the names of the cases.
  PAIRS = InventedCertificates.then do |made|
    root = made.issue("Invented Company Root CA")
    middle = made.issue("Invented Company CA", root)
    server_root = made.issue("Invented Server CA")
    {
      root:, middle:, server_root:,
      company: made.issue(COMPANY, middle),
      stranger: made.issue("OUTRA EMPRESA INVENTADA", middle),
      weak: made.issue("EMPRESA FRACA INVENTADA", middle, key: OpenSSL::PKey::RSA.new(1024)), # too small on purpose: the TLS must refuse it
      server: made.issue("127.0.0.1", server_root, host: "127.0.0.1"),
      server_of_another_host: made.issue("127.0.0.2", server_root, host: "127.0.0.2")
    }
  end
  PEMS = {
    **ALL["pemTexts"],
    "root" => PAIRS[:root].first.to_pem,
    "middle" => PAIRS[:middle].first.to_pem,
    "company" => PAIRS[:company].first.to_pem,
    "serverRoot" => PAIRS[:server_root].first.to_pem,
    "brokenMiddle" => PAIRS[:middle].first.to_pem.sub(/\n.{20}/, "\nAAAA"),
    "damaged" => InventedCertificates.damaged(PAIRS[:company].first.to_der, "30", "31", 4),
    "weak" => PAIRS[:weak].first.to_pem,
    "weakKey" => PAIRS[:weak].last.private_to_pem,
    "companyKey" => PAIRS[:company].last.private_to_pem,
    "damagedKey" => InventedCertificates.damaged_key(PAIRS[:company].last),
    "badCurveKey" => InventedCertificates.damaged(PAIRS[:company].last.private_to_der, "2a8648ce3d030107", "2a8648ce3d030109", label: "PRIVATE KEY"),
    "strangerKey" => PAIRS[:stranger].last.private_to_pem,
    "companyKeyEncrypted" => PAIRS[:company].last.private_to_pem("aes-256-cbc", "invented"),
    "rsaKey" => OpenSSL::PKey::RSA.new(2048).private_to_pem
  }.freeze
  # The secrets of the cases, and a line of each key and of the company's certificate.
  HIDDEN = [*ALL["secrets"], *PEMS.values_at("company", "companyKey", "damagedKey", "strangerKey", "weakKey", "rsaKey", "companyKeyEncrypted").map { |pem| pem.lines[1].chomp }].freeze

  def self.cases(list)
    ALL[list].select { |each| (each.fetch("needs", []) - NEEDS).empty? }
  end

  def self.server(own = PAIRS[:server], old: false)
    ReceivedInvoiceServer.new(own, PAIRS[:root].first, old:)
  end

  # The names of the rules as Ruby writes them, with each PEM in the place of its names.
  def keywords(fields)
    fields.to_h do |name, value|
      value = value["pem"].map { |pem| PEMS.fetch(pem) }.join if value.is_a?(Hash)
      value = value.to_sym if name == "environment" && value.is_a?(String)
      [name.gsub(/[A-Z]/) { "_#{it.downcase}" }.to_sym, value]
    end
  end

  # Calls the function of a case. With a base URL, against the fake server there.
  def call(kase = {}, base_url = @server.base_url, options = {})
    fn = kase.fetch("fn", "listSince")
    base = ALL["base"]
    given = base_url ? {"baseUrl" => base_url, **base["options"]} : {}
    fields = {**base["request"], **base[fn], **kase.fetch("request", {}), **given, **kase.fetch("options", {}), **options}
    BrasilInterface::ReceivedInvoice.public_send(FUNCTIONS.fetch(fn), **keywords(fields))
  end

  # The text of a reply or a document.
  def text_of(recipe)
    text = ALL["texts"].fetch(recipe["text"], recipe["text"])
    recipe.fetch("replace", []).each { |old, new| text = replaced(text, old, new) }
    if recipe["fill"]
      mark, by, times = recipe["fill"]
      text = replaced(text, mark, by * times)
    end
    text + " " * [recipe.fetch("padTo", 0) - text.bytesize, 0].max
  end

  def replaced(text, old, new)
    assert_includes text, old
    text.sub(old) { new }
  end

  # The body of a reply, with its documents.
  def body_of(recipe)
    documents = recipe.fetch("documents", []).map do |document|
      names = {"NSU" => document.fetch("nsu", "000000000000007"), "schema" => document.fetch("schema", "x_v1.01.xsd")}.compact
      content = document["content"] || [Zlib.gzip(text_of(document))].pack("m0")
      "<docZip#{names.map { |name, value| %( #{name}="#{value}") }.join}>#{content}</docZip>"
    end
    text_of(recipe).gsub("{documents}") { documents.join }
  end

  # What a call gave, with the names of the rules.
  def plain(value)
    case value
    when Data then value.to_h.to_h { |name, each| [name.to_s.gsub(/_([a-z])/) { $1.upcase }, plain(each)] }
    when Array then value.map { |each| plain(each) }
    when Symbol then value.to_s
    else value
    end
  end

  # What a call must give, with the text of each document in the place of `sent`.
  def returns_of(expected, recipe)
    return expected.merge("documents" => expected["documents"].each_with_index.map { |each, i| with_text(each, recipe, i) }) if expected&.key?("documents")

    expected && with_text(expected, recipe, 0)
  end

  def with_text(document, recipe, index)
    (document["xml"] == "sent") ? document.merge("xml" => text_of(recipe["documents"][index])) : document
  end

  # The error of a call, after a check that it has no cause and shows nothing secret (receivedInvoice.R10).
  def failure(&)
    error = assert_raises(BrasilInterface::ApiError, &)
    fields = error.instance_variables.map { |name| error.instance_variable_get(name) }
    shown = [error.message, error.inspect, error.full_message, error.detailed_message, fields.inspect].join("\n")

    assert_nil error.cause
    HIDDEN.each { |secret| refute_includes shown, secret }
    error
  end

  # Compares an error with the one of a case. An error with no rule there may have any.
  def assert_refused(expected, error)
    assert_equal [expected["kind"], expected.fetch("rule", error.rule), expected["field"], expected["retryAfter"]],
      [error.kind.to_s, error.rule, error.field, error.retry_after]
    expected.fetch("says", []).each { |text| assert_includes error.message, text }
    expected.fetch("saysNot", []).each { |text| refute_includes error.message, text }
  end

  # A request that got no answer.
  def assert_unanswered(kind, &)
    assert_refused({"kind" => kind, "rule" => "C-ERR-2"}, failure(&))
  end

  def refuses(field, value)
    error = failure { call("request" => {field => value}) }

    assert_refused({"kind" => "invalid_argument", "rule" => "receivedInvoice.R2", "field" => field}, error)
    assert_empty @server.requests
  end
end
