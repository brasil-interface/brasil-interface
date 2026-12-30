# frozen_string_literal: true

require "minitest/autorun"
require "openssl"
require_relative "../lib/brasil_interface/crypto/icp_certificate"

class IcpCertificateTest < Minitest::Test
  def make_chain(not_before:, not_after:, ku:, eku: nil, icp_oid: nil, icp_val: nil)
    ca_key = OpenSSL::PKey::RSA.new(2048)
    ca = OpenSSL::X509::Certificate.new
    ca.version = 2
    ca.serial = 1
    ca.subject = OpenSSL::X509::Name.parse("/CN=TEST-ONLY ICP-Brasil Root")
    ca.issuer = ca.subject
    ca.public_key = ca_key.public_key
    ca.not_before = Time.utc(2020, 1, 1)
    ca.not_after = Time.utc(2035, 1, 1)
    ef = OpenSSL::X509::ExtensionFactory.new
    ef.subject_certificate = ca
    ef.issuer_certificate = ca
    ca.add_extension(ef.create_extension("basicConstraints", "CA:TRUE", true))
    ca.add_extension(ef.create_extension("keyUsage", "keyCertSign,cRLSign", true))
    ca.sign(ca_key, OpenSSL::Digest.new("SHA256"))

    leaf_key = OpenSSL::PKey::RSA.new(2048)
    leaf = OpenSSL::X509::Certificate.new
    leaf.version = 2
    leaf.serial = 2
    leaf.subject = OpenSSL::X509::Name.parse("/CN=TEST-ONLY Holder")
    leaf.issuer = ca.subject
    leaf.public_key = leaf_key.public_key
    leaf.not_before = not_before
    leaf.not_after = not_after
    ef2 = OpenSSL::X509::ExtensionFactory.new
    ef2.subject_certificate = leaf
    ef2.issuer_certificate = ca
    leaf.add_extension(ef2.create_extension("keyUsage", ku, true))
    leaf.add_extension(ef2.create_extension("extendedKeyUsage", eku, false)) if eku
    if icp_oid && icp_val
      other = OpenSSL::ASN1::ASN1Data.new(
        [
          OpenSSL::ASN1::ObjectId.new(icp_oid),
          OpenSSL::ASN1::ASN1Data.new([OpenSSL::ASN1::OctetString.new(icp_val)], 0, :CONTEXT_SPECIFIC)
        ],
        0,
        :CONTEXT_SPECIFIC
      )
      san_der = OpenSSL::ASN1::Sequence.new([other]).to_der
      leaf.add_extension(OpenSSL::X509::Extension.new("2.5.29.17", san_der, false))
    end
    leaf.sign(ca_key, OpenSSL::Digest.new("SHA256"))
    [ca.to_pem, leaf.to_pem]
  end

  def test_valid_ecpf
    ca_pem, leaf_pem = make_chain(
      not_before: Time.utc(2025, 1, 1),
      not_after: Time.utc(2028, 1, 1),
      ku: "digitalSignature",
      eku: "clientAuth",
      icp_oid: "2.16.76.1.3.1",
      icp_val: "010119901234567890900000000000"
    )
    info = BrasilInterface::Crypto::IcpCertificate.inspect_certificate(
      leaf_pem, roots_pem: [ca_pem], now: "2026-06-01", purpose: :signing
    )
    assert_equal "eCPF", info.kind
    assert_equal "12345678909", info.cpf
    assert info.chain_valid
    assert_equal "chain_ok_revocation_unchecked", info.status
    assert_equal "not_checked", info.revocation
  end

  def test_bad_cases
    ca_pem, leaf_pem = make_chain(
      not_before: Time.utc(2025, 1, 1),
      not_after: Time.utc(2026, 1, 1),
      ku: "digitalSignature",
      icp_oid: "2.16.76.1.3.3",
      icp_val: "12345678000195"
    )

    expired = BrasilInterface::Crypto::IcpCertificate.inspect_certificate(leaf_pem, roots_pem: [ca_pem], now: "2026-06-01")
    refute expired.chain_valid
    assert_equal "invalid", expired.status
    assert_equal "expired", expired.failure_reason

    unknown = BrasilInterface::Crypto::IcpCertificate.inspect_certificate(leaf_pem, now: "2025-06-01")
    refute unknown.chain_valid
    assert_equal "unknown_root", unknown.failure_reason

    wrong_purpose = BrasilInterface::Crypto::IcpCertificate.inspect_certificate(
      leaf_pem, roots_pem: [ca_pem], now: "2025-06-01", purpose: :client_auth
    )
    refute wrong_purpose.chain_valid
    assert_equal "wrong_purpose", wrong_purpose.failure_reason

    assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::IcpCertificate.inspect_certificate("not-a-pem")
    end
    assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::IcpCertificate.inspect_certificate(leaf_pem, purpose: :bogus)
    end
  end
end
