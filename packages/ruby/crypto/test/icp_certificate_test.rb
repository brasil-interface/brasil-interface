# frozen_string_literal: true

require "json"
require "minitest/autorun"
require "openssl"
require "timeout"
require_relative "../lib/brasil_interface/crypto/icp_certificate"

# Unit tests for ICP-Brasil certificate inspection.
class IcpCertificateTest < Minitest::Test
  HOSTILE_PATH = File.expand_path("../../../../spec/domains/icpCertificate/hostile-chains.json", __dir__)
  HOSTILE = JSON.parse(File.read(HOSTILE_PATH))

  HOSTILE["sets"].product([nil, [HOSTILE["root"]]]).each do |set, roots|
    define_method("test_hostile_#{set["id"]}_#{roots ? "own" : "default"}_root_ends_fast") do
      info = Timeout.timeout(2) do
        BrasilInterface::Crypto::IcpCertificate.inspect_certificate(
          set["leaf"], intermediates_pem: set["intermediates"], roots_pem: roots, now: HOSTILE["now"]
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
end
