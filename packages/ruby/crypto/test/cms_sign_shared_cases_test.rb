# frozen_string_literal: true

require "json"
require "minitest/autorun"
require "open3"
require_relative "../lib/brasil_interface/crypto/cms_sign"

# Runs the shared spec/cases/cmsSign.json suite in Ruby.
class CmsSignSharedCasesTest < Minitest::Test
  CASES_PATH = File.expand_path("../../../../spec/cases/cmsSign.json", __dir__)
  CASES = JSON.parse(File.read(CASES_PATH)).fetch("cases")

  CASES.each do |tc|
    define_method("test_#{tc["id"].tr(".", "_")}") do
      arg = tc["args"][0]
      if arg["hashAlgorithm"]
        # cmsSign.R4: Ruby's OpenSSL signs CMS with SHA-256 only.
        assert_case_error(arg, {"kind" => "invalid_argument", "rule" => "cmsSign.R4", "field" => "hash_algorithm"})
      elsif tc["expect"]["error"]
        assert_case_error(arg, tc["expect"]["error"])
      else
        assert_case_result(call_sign(arg), tc["expect"]["returns"])
        assert_signs(call_sign(arg).signature, arg["contentUtf8"])
      end
    end
  end

  # The legacy provider is loaded for one file only: it must not stay loaded in the caller's process.
  def test_legacy_provider_is_unloaded
    call_sign(CASES.find { |tc| tc["legacyPfx"] == "rc2-40" }["args"][0])

    refute_includes OpenSSL::Provider.provider_names, "legacy"
  end

  def test_missing_legacy_provider_says_how_to_convert
    lib = File.expand_path("../lib/brasil_interface/crypto/cms_sign", __dir__)
    script = <<~RUBY
      require "json"
      require #{lib.dump}
      arg = JSON.parse(File.read(#{CASES_PATH.dump}))["cases"].find { |tc| tc["legacyPfx"] == "rc2-40" }["args"][0]
      begin
        BrasilInterface::Crypto::CmsSign.sign(content: "x", pfx: arg["pfxBase64"].unpack1("m"), password: arg["password"])
      rescue BrasilInterface::Crypto::Error => e
        puts e.kind, e.rule, e.message
      end
    RUBY
    out, = Open3.capture2({"OPENSSL_MODULES" => "/nonexistent"}, RbConfig.ruby, stdin_data: script)

    assert_match(/\Ainvalid_input\ncmsSign\.R2\n.*old encryption format.*openssl pkcs12 -legacy/, out)
  end

  def call_sign(arg)
    BrasilInterface::Crypto::CmsSign.sign(
      content: arg["contentUtf8"], pfx: arg["pfxBase64"].unpack1("m"), password: arg["password"],
      hash_algorithm: arg.fetch("hashAlgorithm", "SHA-256")
    )
  end

  def assert_case_error(arg, want)
    err = assert_raises(BrasilInterface::Crypto::Error) { call_sign(arg) }

    assert_equal want.values_at("kind", "rule", "field"), [err.kind.to_s, err.rule, err.field]
    refute_includes err.message, arg["password"] unless arg["password"].empty?
  end

  # The signature covers signed attributes, and those cover the content.
  def assert_signs(der, content)
    p7 = OpenSSL::PKCS7.new(der)

    assert p7.verify([], OpenSSL::X509::Store.new, content, OpenSSL::PKCS7::NOVERIFY | OpenSSL::PKCS7::BINARY), "signature: #{p7.error_string}"
    signer = OpenSSL::ASN1.decode(der).value[1].value[0].value.last.value[0]

    assert_equal [0, :CONTEXT_SPECIFIC], [signer.value[3].tag, signer.value[3].tag_class], "no signed attributes"
  end

  def assert_case_result(res, want)
    assert_equal want.values_at("format", "hashAlgorithm", "signerSubject", "signerSerialNumber"),
      [res.format, res.hash_algorithm, res.signer_subject, res.signer_serial_number]
  end
end
