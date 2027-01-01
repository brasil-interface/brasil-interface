# frozen_string_literal: true

require "date"
require "openssl"
require_relative "icp_attributes"
require_relative "roots"

module BrasilInterface
  module Crypto
    # Offline inspection and RFC 5280 chain validation for ICP-Brasil X.509 certificates.
    module IcpCertificate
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
        purpose = :any if purpose.nil?
        validate_purpose!(purpose)
        check_time = parse_now(now)
        intermediates_pem = [] if intermediates_pem.nil?
        validate_texts!("intermediatesPem", intermediates_pem)
        validate_texts!("rootsPem", roots_pem) unless roots_pem.nil?
        validate_size!(intermediates_pem)
        cert, info, allowed = parse_cert(cert_pem)
        reason = precheck_leaf(cert, info, allowed, check_time, purpose) ||
          verify_chain(cert, intermediates_pem, roots_pem, check_time)
        info.with(
          chain_valid: reason.nil?, status: reason ? "invalid" : "chain_ok_revocation_unchecked", failure_reason: reason
        )
      end

      def validate_purpose!(purpose)
        return if VALID_PURPOSES.include?(purpose)

        raise Error.new(
          kind: :invalid_argument, function: "icpCertificate.inspect",
          message: "unsupported purpose", rule: "icpCertificate.R5", field: "purpose"
        )
      end

      def validate_texts!(field, value)
        return if value.is_a?(Array) && value.all?(String)

        raise Error.new(
          kind: :invalid_argument, function: "icpCertificate.inspect",
          message: "#{field} must be an array of PEM texts", rule: "C-OPT-2", field: field
        )
      end

      def validate_size!(intermediates_pem)
        return if intermediates_pem.length <= IcpAttributes::MAX_INTERMEDIATES &&
          intermediates_pem.sum(&:length) <= IcpAttributes::MAX_INTERMEDIATES_CHARS

        raise Error.new(
          kind: :invalid_argument, function: "icpCertificate.inspect",
          message: "intermediates_pem too long", rule: "icpCertificate.R1", field: "intermediatesPem"
        )
      end

      def build_info(cert)
        kind, cpf, cnpj = IcpAttributes.extract_holder(cert)
        Info.new(
          kind: kind, cpf: cpf, cnpj: cnpj, subject: cert.subject.to_s(OpenSSL::X509::Name::RFC2253),
          issuer: cert.issuer.to_s(OpenSSL::X509::Name::RFC2253), serial_number: cert.serial.to_s(16),
          valid_from: cert.not_before.utc.strftime("%Y-%m-%d"), valid_until: cert.not_after.utc.strftime("%Y-%m-%d"),
          purposes: IcpAttributes.extract_purposes(cert), chain_valid: false, revocation: "not_checked",
          status: "invalid", failure_reason: nil
        )
      end

      def parse_now(now)
        return Time.now.utc if now.nil?
        raise TypeError unless now.is_a?(String) && now.match?(/\A(?!0000)\d{4}-\d{2}-\d{2}\z/)

        d = Date.iso8601(now)
        Time.utc(d.year, d.month, d.day)
      rescue ArgumentError, TypeError # a text that is not valid UTF-8 too
        raise Error.new(
          kind: :invalid_argument, function: "icpCertificate.inspect",
          message: "now must be YYYY-MM-DD", rule: "C-SIG-10", field: "now"
        )
      end

      def parse_cert(cert_pem)
        raise TypeError unless cert_pem.is_a?(String) && cert_pem.include?("BEGIN CERTIFICATE")

        cert = IcpAttributes.read_pem(cert_pem)
        [cert, build_info(cert), Algorithms.allowed?(cert)]
      # OpenSSL reads a field, a bad date for example, only when it is asked for. Deep nesting ends the small stack of a
      # Thread or a Fiber.
      rescue StandardError, SystemStackError
        raise Error.new(
          kind: :invalid_input, function: "icpCertificate.inspect",
          message: "invalid PEM certificate", rule: "icpCertificate.R1"
        )
      end

      def precheck_leaf(cert, info, allowed, check_time, purpose)
        return "weak_algorithm" unless allowed
        return "wrong_purpose" unless IcpAttributes.matches_purpose?(cert, info.purposes, purpose)
        return "not_yet_valid" if check_time < cert.not_before
        return "expired" if check_time > cert.not_after

        nil
      end

      # The reason of the failure, or nil.
      def verify_chain(cert, intermediates_pem, roots_pem, check_time)
        store = OpenSSL::X509::Store.new
        store.time = check_time
        store.flags = OpenSSL::X509::V_FLAG_POLICY_CHECK
        roots = (roots_pem || Roots::DEFAULT_PEM).map { |r| IcpAttributes.read_pem(r) }
        roots.each { |r| store.add_cert(r) }
        intermediates = IcpAttributes.parse_optional_certs(intermediates_pem)
        ctx = OpenSSL::X509::StoreContext.new(store, cert, intermediates)
        return map_store_error(ctx.error) unless ctx.verify

        check_built_chain(ctx.chain || [], cert, roots)
      rescue StandardError, SystemStackError # a root that cannot be read
        "invalid_chain"
      end

      def check_built_chain(built, cert, roots)
        return "unknown_root" if built.length > MAX_CHAIN_CAS + 2 # the certificate, the CAs and the root
        # Both ends are compared byte by byte, whatever the library says.
        return "unknown_root" unless built.first&.to_der == cert.to_der
        return "unknown_root" unless roots.any? { |r| r.to_der == built.last.to_der }
        # The certificate and the CAs were checked before the search. The signature of the root is not checked.
        return "weak_algorithm" unless Algorithms.key_allowed?(built.last)

        nil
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
