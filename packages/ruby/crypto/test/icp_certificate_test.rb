# frozen_string_literal: true

require "json"
require "minitest/autorun"
require "openssl"
require "timeout"
require_relative "../lib/brasil_interface/crypto/icp_certificate"

# Unit tests for ICP-Brasil certificate inspection.
class IcpCertificateTest < Minitest::Test
  SPEC_DIR = File.expand_path("../../../../spec/domains/icpCertificate", __dir__)
  HOSTILE = %w[hostile-chains.json hostile-chains-signed.json].flat_map do |file|
    doc = JSON.parse(File.read(File.join(SPEC_DIR, file)))
    doc["sets"].product([nil, [doc["root"]]], [doc["now"]])
  end

  HOSTILE.each do |set, roots, now|
    define_method("test_hostile_#{set["id"]}_#{roots ? "own" : "default"}_root_ends_fast") do
      info = Timeout.timeout(2) do
        BrasilInterface::Crypto::IcpCertificate.inspect_certificate(
          set["leaf"], intermediates_pem: set["intermediates"], roots_pem: roots, now: now
        )
      end

      assert_equal [false, "unknown_root"], [info.chain_valid, info.failure_reason]
    end
  end

  def make_ca
    key = OpenSSL::PKey::RSA.new(2048)
    ca = build_cert(1, "/CN=TEST-ONLY ICP-Brasil Root", key.public_key, Time.utc(2020, 1, 1), Time.utc(2035, 1, 1))
    ca.issuer = ca.subject
    add_ca_exts(ca)
    ca.sign(key, OpenSSL::Digest.new("SHA256"))
    [key, ca]
  end

  def build_cert(serial, subj, pubkey, not_before, not_after)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = serial
    cert.subject = OpenSSL::X509::Name.parse(subj)
    cert.public_key = pubkey
    cert.not_before = not_before
    cert.not_after = not_after
    cert
  end

  def add_ca_exts(issuer)
    ef = OpenSSL::X509::ExtensionFactory.new(issuer, issuer)
    issuer.add_extension(ef.create_extension("basicConstraints", "CA:TRUE", true))
    issuer.add_extension(ef.create_extension("keyUsage", "keyCertSign,cRLSign", true))
  end

  def make_leaf(ca_key, issuer, dates:, key_usage:, san: nil)
    leaf_key = OpenSSL::PKey::RSA.new(2048)
    leaf = build_cert(2, "/CN=TEST-ONLY Holder", leaf_key.public_key, dates[0], dates[1])
    leaf.issuer = issuer.subject
    ef = OpenSSL::X509::ExtensionFactory.new(leaf, issuer)
    leaf.add_extension(ef.create_extension("keyUsage", key_usage, true))
    add_san(leaf, san[0], san[1]) if san
    leaf.sign(ca_key, OpenSSL::Digest.new("SHA256"))
    leaf
  end

  def add_san(leaf, oid, val)
    val_node = OpenSSL::ASN1::ASN1Data.new([OpenSSL::ASN1::OctetString.new(val)], 0, :CONTEXT_SPECIFIC)
    other = OpenSSL::ASN1::ASN1Data.new([OpenSSL::ASN1::ObjectId.new(oid), val_node], 0, :CONTEXT_SPECIFIC)
    leaf.add_extension(OpenSSL::X509::Extension.new("2.5.29.17", OpenSSL::ASN1::Sequence.new([other]).to_der, false))
  end

  def test_valid_ecpf
    ca_key, issuer = make_ca
    san = ["2.16.76.1.3.1", "010119901234567890900000000000"]
    leaf = make_leaf(ca_key, issuer, dates: [Time.utc(2025, 1, 1), Time.utc(2028, 1, 1)],
      key_usage: "digitalSignature", san: san)
    info = BrasilInterface::Crypto::IcpCertificate.inspect_certificate(
      leaf.to_pem, roots_pem: [issuer.to_pem], now: "2026-06-01", purpose: :signing
    )

    assert_equal %w[eCPF 12345678909], [info.kind, info.cpf]
    assert info.chain_valid
    assert_equal %w[chain_ok_revocation_unchecked not_checked], [info.status, info.revocation]
  end

  def test_root_over_the_pem_limit_is_handled_as_a_malformed_one
    ca_key, issuer = make_ca
    leaf = make_leaf(ca_key, issuer, dates: [Time.utc(2025, 1, 1), Time.utc(2028, 1, 1)], key_usage: "digitalSignature")
    ["not-a-pem", issuer.to_pem.ljust(65_537, "x")].each do |root|
      info = BrasilInterface::Crypto::IcpCertificate.inspect_certificate(
        leaf.to_pem, roots_pem: [issuer.to_pem, root], now: "2026-06-01"
      )

      assert_equal "invalid_chain", info.failure_reason
    end
  end

  def test_size_of_all_intermediates_is_limited_before_the_certificate_is_read
    at_the_limit = ["x" * 65_536] * 8
    at_limit, over = [at_the_limit, at_the_limit + ["x"]].map do |pems|
      assert_raises(BrasilInterface::Crypto::Error) do
        BrasilInterface::Crypto::IcpCertificate.inspect_certificate("not-a-pem", intermediates_pem: pems)
      end
    end

    assert_equal :invalid_input, at_limit.kind
    assert_equal [:invalid_argument, "icpCertificate.R1", "intermediatesPem"], [over.kind, over.rule, over.field]
  end

  def test_malformed_certificates_give_invalid_input_or_a_result
    doc = JSON.parse(File.read(File.expand_path("../../../../spec/domains/icpCertificate/malformed.json", __dir__)))
    inspect = lambda do |pem|
      BrasilInterface::Crypto::IcpCertificate.inspect_certificate(
        pem, intermediates_pem: [doc["ca"]], roots_pem: [doc["root"]], now: doc["now"]
      )
    rescue BrasilInterface::Crypto::Error => e
      assert_equal :invalid_input, e.kind
      nil
    end
    doc["malformed"].each_value(&inspect)

    refute(doc["refused"].each_value.any? { |pem| inspect.call(pem)&.chain_valid })
    assert_empty(doc["noHolder"].each_value.filter_map { |pem| inspect.call(pem)&.cpf })
  end

  def test_refuses_what_follows_the_certificate_in_its_block
    doc = JSON.parse(File.read(File.expand_path("../../../../spec/domains/icpCertificate/limited.json", __dir__)))
    pem = doc["chains"]["onTheCertificate"]["ca"].sub("\n-----END", "-AAAA\n-----END")
    error = assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::IcpCertificate.inspect_certificate(pem)
    end

    assert_equal :invalid_input, error.kind
  end

  # A Thread and a Fiber have a small stack, and SystemStackError is not a StandardError.
  def test_deep_nesting_gives_invalid_input_or_a_result
    doc = JSON.parse(File.read(File.expand_path("../../../../spec/domains/icpCertificate/nested.json", __dir__)))
    inspect = lambda do |leaf, cas, root = doc["root"]|
      BrasilInterface::Crypto::IcpCertificate.inspect_certificate(
        leaf, intermediates_pem: cas, roots_pem: [root], now: doc["now"]
      )
    rescue BrasilInterface::Crypto::Error => e
      e.kind
    end
    run = lambda do
      doc["certificates"].map { |id, pem| [id, inspect.call(pem, [doc["ca"]])] } +
        doc["intermediates"].map { |id, pem| ["CA #{id}", inspect.call(doc["leaf"], [pem, doc["ca"]])] } +
        [["root", inspect.call(doc["leaf"], [doc["ca"]], doc["nestedRoot"])]]
    end
    (Thread.new(&run).value + Fiber.new(&run).resume).each do |id, got|
      assert(got == :invalid_input || got.is_a?(BrasilInterface::Crypto::IcpCertificate::Info), "case #{id}")
      assert got.chain_valid, "case #{id}" if id.start_with?("CA ") # it is left out, and the good copy next to it is used
    end
  end

  def test_an_extension_that_cannot_be_read_does_not_pass_signing
    doc = JSON.parse(File.read(File.expand_path("../../../../spec/domains/icpCertificate/signing.json", __dir__)))
    doc["refused"].each do |id, pem|
      info = BrasilInterface::Crypto::IcpCertificate.inspect_certificate(
        pem, intermediates_pem: [doc["ca"]], roots_pem: [doc["root"]], now: doc["now"], purpose: :signing
      )

      refute info.chain_valid, id
    rescue BrasilInterface::Crypto::Error => e
      assert_equal :invalid_input, e.kind, id
    end
  end

  def test_the_roots_of_the_package_pass
    BrasilInterface::Crypto::Roots::DEFAULT_PEM.each do |root|
      assert BrasilInterface::Crypto::IcpCertificate.inspect_certificate(root, now: "2026-06-01").chain_valid
    end
  end

  # Shapes that are not a SAN: a string, a cut sequence, then otherNames in hex with no value, an empty [0], nothing,
  # a value outside [0], a string for the OID, and a primitive [0].
  def test_malformed_san_gives_no_holder
    oid = "0605604c010301"
    names = ["a007#{oid}", "a009#{oid}a000", "a000", "a00a#{oid}0c0130", "a0050c0130a000", "8003616263"]
    sans = names.map { |hex| format("30%02x%s", hex.length / 2, hex) } + %w[0c0178 3020a0]
    ca_key, issuer = make_ca
    sans.each do |san|
      leaf = make_leaf(ca_key, issuer, dates: [Time.utc(2025, 1, 1), Time.utc(2028, 1, 1)], key_usage: "digitalSignature")
      leaf.add_extension(OpenSSL::X509::Extension.new("2.5.29.17", [san].pack("H*"), false))
      leaf.sign(ca_key, OpenSSL::Digest.new("SHA256"))
      info = BrasilInterface::Crypto::IcpCertificate.inspect_certificate(leaf.to_pem, roots_pem: [issuer.to_pem])

      assert_equal ["other", nil, nil], [info.kind, info.cpf, info.cnpj], san
    end
  end

  def test_expired_alnum_ecnpj
    ca_key, issuer = make_ca
    leaf = make_leaf(ca_key, issuer, dates: [Time.utc(2025, 1, 1), Time.utc(2026, 1, 1)],
      key_usage: "digitalSignature", san: %w[2.16.76.1.3.3 12AB34CD000195])
    exp = BrasilInterface::Crypto::IcpCertificate.inspect_certificate(
      leaf.to_pem, roots_pem: [issuer.to_pem], now: "2026-06-01"
    )

    assert_equal %w[eCNPJ 12AB34CD000195], [exp.kind, exp.cnpj]
    assert_equal %w[invalid expired], [exp.status, exp.failure_reason]
  end

  def test_unknown_root_and_wrong_purpose
    ca_key, issuer = make_ca
    leaf = make_leaf(ca_key, issuer, dates: [Time.utc(2025, 1, 1), Time.utc(2028, 1, 1)], key_usage: "digitalSignature")
    unk = BrasilInterface::Crypto::IcpCertificate.inspect_certificate(leaf.to_pem, now: "2026-06-01")
    wrong = BrasilInterface::Crypto::IcpCertificate.inspect_certificate(
      leaf.to_pem, roots_pem: [issuer.to_pem], now: "2026-06-01", purpose: :client_auth
    )

    assert_equal %w[unknown_root wrong_purpose], [unk.failure_reason, wrong.failure_reason]
    assert_raises(BrasilInterface::Crypto::Error) { BrasilInterface::Crypto::IcpCertificate.inspect_certificate("bad") }
  end

  # Ruby looks for PEM text in what it cannot read as DER, and the check before it does not see that certificate.
  def test_never_reads_pem_inside_a_certificate
    ca_key, issuer = make_ca
    leaf = make_leaf(ca_key, issuer, dates: [Time.utc(2025, 1, 1), Time.utc(2028, 1, 1)], key_usage: "digitalSignature")
    empty = OpenSSL::ASN1::Sequence.new([OpenSSL::ASN1::Null.new(nil)])
    hidden = OpenSSL::ASN1::Sequence.new([empty, OpenSSL::ASN1::OctetString.new("\n#{leaf.to_pem}")]).to_der
    pem = "-----BEGIN CERTIFICATE-----\n#{[hidden].pack("m0")}\n-----END CERTIFICATE-----\n"

    err = assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::IcpCertificate.inspect_certificate(pem)
    end
    assert_equal :invalid_input, err.kind
  end

  def test_refuses_an_option_that_is_not_a_list_of_texts
    [{intermediates_pem: "one text"}, {intermediates_pem: [1]}, {roots_pem: "one text"}, {roots_pem: [1]}].each do |options|
      error = assert_raises(BrasilInterface::Crypto::Error) do
        BrasilInterface::Crypto::IcpCertificate.inspect_certificate("not-a-pem", **options)
      end
      assert_equal [:invalid_argument, "C-OPT-2"], [error.kind, error.rule]
    end
  end

  def test_refuses_a_now_that_is_not_a_date
    ["", "2026-06-01\xff", 20_260_601].each do |now|
      error = assert_raises(BrasilInterface::Crypto::Error) do
        BrasilInterface::Crypto::IcpCertificate.inspect_certificate("not-a-pem", now: now)
      end
      assert_equal [:invalid_argument, "C-SIG-10"], [error.kind, error.rule]
    end
  end

  def test_an_option_that_is_nil_is_absent
    absent = {intermediates_pem: nil, roots_pem: nil, now: nil, purpose: nil}
    error = assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::IcpCertificate.inspect_certificate("not-a-pem", **absent)
    end
    assert_equal :invalid_input, error.kind
  end
end
