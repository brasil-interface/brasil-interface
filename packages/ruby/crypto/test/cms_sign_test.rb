# frozen_string_literal: true

require "minitest/autorun"
require "openssl"
require "open3"
require "tmpdir"
require_relative "../lib/brasil_interface/crypto/cms_sign"

class CmsSignTest < Minitest::Test
  def make_test_pfx(bits: 2048, password: "test-only-pass")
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
    p12 = OpenSSL::PKCS12.create(password, "test-a1", key, cert)
    [p12.to_der, cert.to_pem]
  end

  def test_sign_metadata
    pfx, _cert_pem = make_test_pfx
    res = BrasilInterface::Crypto::CmsSign.sign(content: "TEST-ONLY", pfx: pfx, password: "test-only-pass")

    assert_equal ["cms_detached_der", "SHA-256", "CN=TEST-ONLY A1 Signer", "1234"],
      [res.format, res.hash_algorithm, res.signer_subject, res.signer_serial_number]
  end

  def test_sign_verifies_with_openssl_and_rejects_tampered
    pfx, cert_pem = make_test_pfx
    content = "TEST-ONLY document payload for detached CMS signing"
    res = BrasilInterface::Crypto::CmsSign.sign(content: content, pfx: pfx, password: "test-only-pass")
    Dir.mktmpdir do |dir|
      File.binwrite("#{dir}/doc.bin", content)
      File.binwrite("#{dir}/sig.p7s", res.signature)
      File.write("#{dir}/ca.pem", cert_pem)
      _out, _err, st = Open3.capture3(
        "openssl", "cms", "-verify", "-binary", "-inform", "DER",
        "-in", "#{dir}/sig.p7s", "-content", "#{dir}/doc.bin",
        "-CAfile", "#{dir}/ca.pem", "-no_check_time", "-out", "#{dir}/out.bin"
      )

      assert_predicate st, :success?

      File.binwrite("#{dir}/doc.bin", "#{content}X")
      _o2, _e2, st2 = Open3.capture3(
        "openssl", "cms", "-verify", "-binary", "-inform", "DER",
        "-in", "#{dir}/sig.p7s", "-content", "#{dir}/doc.bin",
        "-CAfile", "#{dir}/ca.pem", "-no_check_time", "-out", "#{dir}/out2.bin"
      )

      refute_predicate st2, :success?
    end
  end

  def test_rejects_wrong_password_without_leaking
    pfx, _cert_pem = make_test_pfx
    secret = "super-secret-wrong-pass-999"
    err = assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::CmsSign.sign(content: "abc", pfx: pfx, password: secret)
    end

    assert_equal [:invalid_input, "cmsSign.R2"], [err.kind, err.rule]
    refute_includes err.message, secret
  end

  def test_rejects_weak_hash
    pfx, _cert_pem = make_test_pfx
    err = assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::CmsSign.sign(content: "abc", pfx: pfx, password: "test-only-pass", hash_algorithm: "SHA-1")
    end

    assert_equal [:invalid_argument, "cmsSign.R4"], [err.kind, err.rule]
  end

  def test_rejects_weak_key
    weak_pfx, _c = make_test_pfx(bits: 1024)
    err = assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::CmsSign.sign(content: "abc", pfx: weak_pfx, password: "test-only-pass")
    end

    assert_equal [:invalid_input, "cmsSign.R3"], [err.kind, err.rule]
  end
end
