# frozen_string_literal: true

require "json"
require "minitest/autorun"
require_relative "../lib/brasil_interface/crypto/icp_certificate"

# Runs the shared spec/cases/icpCertificate.json suite in Ruby.
class IcpCertificateSharedCasesTest < Minitest::Test
  CASES_PATH = File.expand_path("../../../../spec/cases/icpCertificate.json", __dir__)
  CASES = JSON.parse(File.read(CASES_PATH)).fetch("cases")
  PURPOSE_MAP = {"any" => :any, "signing" => :signing, "clientAuth" => :client_auth}.freeze

  CASES.each do |tc|
    define_method("test_#{tc["id"].tr(".", "_")}") do
      opts = tc["options"] || {}
      exp = tc["expect"]
      if exp["error"]
        err = assert_raises(BrasilInterface::Crypto::Error) { call_inspect(tc["args"][0], opts) }
        assert_equal exp["error"]["kind"], err.kind.to_s
      else
        assert_case_result(call_inspect(tc["args"][0], opts), exp["returns"])
      end
    end
  end

  def call_inspect(pem, opts)
    BrasilInterface::Crypto::IcpCertificate.inspect_certificate(
      pem,
      intermediates_pem: opts["intermediatesPem"] || [],
      roots_pem: opts["rootsPem"],
      now: opts["now"],
      purpose: PURPOSE_MAP.fetch(opts["purpose"] || "any", :bogus)
    )
  end

  def assert_case_result(info, want)
    got = [info.kind, info.cpf, info.cnpj, info.chain_valid, info.revocation, info.status]
    expected = [
      want["kind"], want["cpf"], want["cnpj"], want["chainValid"],
      want["revocation"], want["status"]
    ]

    assert_equal expected, got
    assert_equal want["purposes"], info.purposes if want.key?("purposes")
    # A list holds the reasons the rule allows (icpCertificate.R3).
    assert_includes [want["failureReason"]].flatten, info.failure_reason
  end
end
