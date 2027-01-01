# frozen_string_literal: true

require "json"
require "minitest/autorun"
require "openssl"
require_relative "../lib/brasil_interface/crypto/cms_sign"

class CmsSignTest < Minitest::Test
  def make_test_material(bits: 2048, password: "pw-#{Process.pid}", others: [])
    key = OpenSSL::PKey::RSA.new(bits)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 0x1234
    cert.subject = OpenSSL::X509::Name.parse("/CN=TEST-ONLY A1 Signer")
    cert.issuer = cert.subject
    cert.public_key = key.public_key
    cert.not_before = Time.utc(2026, 1, 1)
    cert.not_after = Time.utc(2027, 1, 1)
    ef = OpenSSL::X509::ExtensionFactory.new
    ef.subject_certificate = cert
    ef.issuer_certificate = cert
    cert.add_extension(ef.create_extension("keyUsage", "digitalSignature,nonRepudiation", true))
    cert.sign(key, OpenSSL::Digest.new("SHA256"))
    p12 = OpenSSL::PKCS12.create(password, "test-a1", key, cert, others)
    [p12.to_der, cert, password]
  end

  def test_sign_metadata
    pfx, _cert, pw = make_test_material
    res = BrasilInterface::Crypto::CmsSign.sign(content: "TEST-ONLY", pfx: pfx, password: pw)

    assert_equal ["cms_detached_der", "SHA-256", "CN=TEST-ONLY A1 Signer", "1234"],
      [res.format, res.hash_algorithm, res.signer_subject, res.signer_serial_number]
  end

  def test_sign_verifies_in_memory_and_rejects_tampered
    pfx, cert, pw = make_test_material
    content = "TEST-ONLY document payload for detached CMS signing"
    res = BrasilInterface::Crypto::CmsSign.sign(content: content, pfx: pfx, password: pw)
    p7 = OpenSSL::PKCS7.new(res.signature)
    store = OpenSSL::X509::Store.new
    store.add_cert(cert)
    flags = OpenSSL::PKCS7::BINARY | OpenSSL::PKCS7::NOVERIFY

    assert p7.verify([cert], store, content, flags)
    refute p7.verify([cert], store, "#{content}X", flags)
  end

  def test_rejects_wrong_password_without_leaking
    pfx, _cert, pw = make_test_material
    wrong = "wrong-#{pw}-999"
    err = assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::CmsSign.sign(content: "abc", pfx: pfx, password: wrong)
    end

    assert_equal [:invalid_input, "cmsSign.R2"], [err.kind, err.rule]
    refute_includes err.message, wrong
  end

  def test_rejects_weak_hash
    pfx, _cert, pw = make_test_material
    err = assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::CmsSign.sign(content: "abc", pfx: pfx, password: pw, hash_algorithm: "SHA-1")
    end

    assert_equal [:invalid_argument, "cmsSign.R4"], [err.kind, err.rule]
  end

  def test_refuses_a_value_of_the_wrong_type
    given = {content: "abc", pfx: "abc", password: "test-only-pass"}
    {content: :invalid_input, pfx: :invalid_input, password: :invalid_argument}.each do |field, kind|
      err = assert_raises(BrasilInterface::Crypto::Error) do
        BrasilInterface::Crypto::CmsSign.sign(**given, field => 1)
      end

      assert_equal [kind, field.to_s], [err.kind, err.field]
    end
  end

  def test_a_hash_that_is_nil_is_the_default
    pfx, _cert, pw = make_test_material
    signed = BrasilInterface::Crypto::CmsSign.sign(content: "abc", pfx: pfx, password: pw, hash_algorithm: nil)

    assert_equal "SHA-256", signed.hash_algorithm
  end

  def test_rejects_weak_key
    weak_pfx, _cert, pw = make_test_material(bits: 1024)
    err = assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::CmsSign.sign(content: "abc", pfx: weak_pfx, password: pw)
    end

    assert_equal [:invalid_input, "cmsSign.R3"], [err.kind, err.rule]
  end

  # OpenSSL joins such parts into other bytes than the reader of the limits would.
  def test_an_octet_string_with_a_part_of_another_type_is_malformed
    node = OpenSSL::ASN1.decode("\x24\x06\x04\x01A\x03\x01\x00".b)

    assert_raises(ArgumentError) { BrasilInterface::Crypto::PfxLimits.send(:octets, node) }
  end

  # OpenSSL raises the parent of ASN1Error for it.
  def test_a_file_that_openssl_cannot_read_is_malformed
    refute BrasilInterface::Crypto::PfxLimits.within?("\x0A\x01\xFF".b)
  end

  # A certificate next to the one of the signer. The key is made here, so that none is saved.
  def test_refuses_a_file_with_a_relative_crl_name
    cases = JSON.parse(File.read(File.expand_path("../../../../spec/cases/icpCertificate.json", __dir__)))["cases"]
    pfx = %w[crl_full_urls crl_relative_name].map do |name|
      pem = cases.find { |c| c["id"] == "icpCertificate.inspect.#{name}" }["args"][0]
      make_test_material(password: "pw", others: [OpenSSL::X509::Certificate.new(pem)])[0]
    end

    refute_empty BrasilInterface::Crypto::CmsSign.sign(content: "abc", pfx: pfx[0], password: "pw").signature
    err = assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::CmsSign.sign(content: "abc", pfx: pfx[1], password: "pw")
    end

    assert_equal [:invalid_input, "cmsSign.R2"], [err.kind, err.rule]
  end
end
