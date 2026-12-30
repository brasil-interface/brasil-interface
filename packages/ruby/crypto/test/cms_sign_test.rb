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

  def test_sign_and_verify_with_openssl
    pfx, cert_pem = make_test_pfx
    content = "TEST-ONLY document payload for detached CMS signing"
    res = BrasilInterface::Crypto::CmsSign.sign(content: content, pfx: pfx, password: "test-only-pass")
    assert_equal "cms_detached_der", res.format
    assert_equal "SHA-256", res.hash_algorithm
    assert_equal "CN=TEST-ONLY A1 Signer", res.signer_subject
    assert_equal "1234", res.signer_serial_number

    Dir.mktmpdir do |dir|
      File.binwrite("#{dir}/doc.bin", content)
      File.binwrite("#{dir}/sig.p7s", res.signature)
      File.write("#{dir}/ca.pem", cert_pem)
      _out, err, st = Open3.capture3(
        "openssl", "cms", "-verify", "-binary", "-inform", "DER",
        "-in", "#{dir}/sig.p7s", "-content", "#{dir}/doc.bin",
        "-CAfile", "#{dir}/ca.pem", "-no_check_time", "-out", "#{dir}/out.bin"
      )
      assert st.success?, err

      File.binwrite("#{dir}/doc.bin", "#{content}X")
      _o2, _e2, st2 = Open3.capture3(
        "openssl", "cms", "-verify", "-binary", "-inform", "DER",
        "-in", "#{dir}/sig.p7s", "-content", "#{dir}/doc.bin",
        "-CAfile", "#{dir}/ca.pem", "-no_check_time", "-out", "#{dir}/out2.bin"
      )
      refute st2.success?
    end
  end

  def test_rejects_bad_inputs_without_leaking_password
    pfx, _cert_pem = make_test_pfx
    secret = "super-secret-wrong-pass-999"
    err = assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::CmsSign.sign(content: "abc", pfx: pfx, password: secret)
    end
    assert_equal :invalid_input, err.kind
    assert_equal "cmsSign.R2", err.rule
    refute_includes err.message, secret

    err_hash = assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::CmsSign.sign(content: "abc", pfx: pfx, password: "test-only-pass", hash_algorithm: "SHA-1")
    end
    assert_equal :invalid_argument, err_hash.kind
    assert_equal "cmsSign.R4", err_hash.rule

    weak_pfx, _c = make_test_pfx(bits: 1024)
    err_weak = assert_raises(BrasilInterface::Crypto::Error) do
      BrasilInterface::Crypto::CmsSign.sign(content: "abc", pfx: weak_pfx, password: "test-only-pass")
    end
    assert_equal :invalid_input, err_weak.kind
    assert_equal "cmsSign.R3", err_weak.rule
  end
end
