# frozen_string_literal: true

require "date"
require "openssl"
require_relative "icp_attributes"
require_relative "roots"

module BrasilInterface
  module Crypto
    # Offline inspection and RFC 5280 chain validation for ICP-Brasil X.509 certificates.
    module IcpCertificate
      WEAK_ALGOS = %w[md2WithRSAEncryption md5WithRSAEncryption sha1WithRSAEncryption ecdsa-with-SHA1
        dsaWithSHA1].freeze
      # icpCertificate.R3: the most CA certificates allowed between the certificate and the root.
      MAX_CHAIN_CAS = 3
      VALID_PURPOSES = %i[any signing client_auth].freeze
      UNKNOWN_ROOT_CODES = [
        OpenSSL::X509::V_ERR_DEPTH_ZERO_SELF_SIGNED_CERT,
        OpenSSL::X509::V_ERR_SELF_SIGNED_CERT_IN_CHAIN,
        OpenSSL::X509::V_ERR_UNABLE_TO_GET_ISSUER_CERT_LOCALLY
      ].freeze

      Info = Data.define(
        :kind, :cpf, :cnpj, :subject, :issuer, :serial_number,
        :valid_from, :valid_until, :purposes, :chain_valid,
        :revocation, :status, :failure_reason
      )

      module_function

      def inspect_certificate(cert_pem, intermediates_pem: [], roots_pem: nil, now: nil, purpose: :any)
        validate_purpose!(purpose)
        check_time = parse_now(now)
        validate_size!(intermediates_pem)
        cert = parse_cert(cert_pem)
        chain_valid, failure_reason = verify_chain(cert, intermediates_pem, roots_pem, check_time, purpose)
        build_info(cert, chain_valid, failure_reason)
      end

      def validate_purpose!(purpose)
        return if VALID_PURPOSES.include?(purpose)

        raise Error.new(
          kind: :invalid_argument, function: "icpCertificate.inspect",
          message: "unsupported purpose", rule: "icpCertificate.R5", field: "purpose"
        )
      end

      def validate_size!(intermediates_pem)
        return if intermediates_pem.sum(&:length) <= IcpAttributes::MAX_INTERMEDIATES_CHARS

        raise Error.new(
          kind: :invalid_argument, function: "icpCertificate.inspect",
          message: "intermediates_pem too long", rule: "icpCertificate.R1", field: "intermediatesPem"
        )
      end

      def build_info(cert, chain_valid, failure_reason)
        kind, cpf, cnpj = IcpAttributes.extract_holder(cert)
        Info.new(
          kind: kind, cpf: cpf, cnpj: cnpj, subject: cert.subject.to_s(OpenSSL::X509::Name::RFC2253),
          issuer: cert.issuer.to_s(OpenSSL::X509::Name::RFC2253), serial_number: cert.serial.to_s(16),
          valid_from: cert.not_before.utc.strftime("%Y-%m-%d"), valid_until: cert.not_after.utc.strftime("%Y-%m-%d"),
          purposes: IcpAttributes.extract_purposes(cert), chain_valid: chain_valid, revocation: "not_checked",
          status: chain_valid ? "chain_ok_revocation_unchecked" : "invalid", failure_reason: failure_reason
        )
      end

      def parse_now(now)
        return Time.now.utc if now.nil?
        raise TypeError unless now.is_a?(String) && now.match?(/\A\d{4}-\d{2}-\d{2}\z/)

        d = Date.iso8601(now)
        Time.utc(d.year, d.month, d.day)
      rescue Date::Error, TypeError
        raise Error.new(
          kind: :invalid_argument, function: "icpCertificate.inspect",
          message: "now must be YYYY-MM-DD", rule: "C-SIG-10", field: "now"
        )
      end

      def parse_cert(cert_pem)
        raise TypeError unless cert_pem.is_a?(String) && cert_pem.include?("BEGIN CERTIFICATE")

        IcpAttributes.read_pem(cert_pem)
      rescue OpenSSL::X509::CertificateError, TypeError
        raise Error.new(
          kind: :invalid_input, function: "icpCertificate.inspect",
          message: "invalid PEM certificate", rule: "icpCertificate.R1"
        )
      end

      def verify_chain(cert, intermediates_pem, roots_pem, check_time, purpose)
        pre = precheck_leaf(cert, check_time, purpose)
        return [false, pre] if pre

        run_store_verify(cert, intermediates_pem, roots_pem, check_time)
      rescue OpenSSL::X509::CertificateError, OpenSSL::X509::StoreError
        [false, "invalid_chain"]
      end

      def precheck_leaf(cert, check_time, purpose)
        return "weak_algorithm" if weak_cert?(cert, check_sig: true)
        return "wrong_purpose" unless IcpAttributes.matches_purpose?(cert, purpose)
        return "not_yet_valid" if check_time < cert.not_before.utc
        return "expired" if check_time > cert.not_after.utc

        nil
      end

      def run_store_verify(cert, intermediates_pem, roots_pem, check_time)
        store = OpenSSL::X509::Store.new
        store.time = check_time
        roots = (roots_pem || Roots::DEFAULT_PEM).map { |r| IcpAttributes.read_pem(r) }
        roots.each { |r| store.add_cert(r) }
        intermediates = IcpAttributes.parse_optional_certs(intermediates_pem)
        ctx = OpenSSL::X509::StoreContext.new(store, cert, intermediates)
        return [false, map_store_error(ctx.error)] unless ctx.verify

        check_built_chain(ctx.chain || [], cert, roots)
      end

      def check_built_chain(built, cert, roots)
        return [false, "unknown_root"] if built.length > MAX_CHAIN_CAS + 2 # the certificate, the CAs and the root
        # Both ends are compared byte by byte, whatever the library says.
        return [false, "unknown_root"] unless built.first&.to_der == cert.to_der
        return [false, "unknown_root"] unless roots.any? { |r| r.to_der == built.last.to_der }

        built.each_with_index do |c, idx|
          return [false, "weak_algorithm"] if weak_cert?(c, check_sig: idx < built.length - 1)
        end
        [true, nil]
      end

      def weak_cert?(cert, check_sig:)
        return true if check_sig && WEAK_ALGOS.include?(cert.signature_algorithm)

        cert.public_key.is_a?(OpenSSL::PKey::RSA) && cert.public_key.n.num_bits < 2048
      end

      def map_store_error(code)
        return "expired" if code == OpenSSL::X509::V_ERR_CERT_HAS_EXPIRED
        return "not_yet_valid" if code == OpenSSL::X509::V_ERR_CERT_NOT_YET_VALID
        return "unknown_root" if UNKNOWN_ROOT_CODES.include?(code)

        "invalid_chain"
      end
    end
  end
end
