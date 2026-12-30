# frozen_string_literal: true

require "date"
require "openssl"
require_relative "roots"

module BrasilInterface
  module Crypto
    # Structured error for crypto package operations.
    class Error < ArgumentError
      attr_reader :kind, :function, :rule, :field

      def initialize(kind:, function:, message:, rule:, field: nil)
        super(message)
        @kind = kind
        @function = function
        @rule = rule
        @field = field
      end
    end

    # Offline inspection and RFC 5280 chain validation for ICP-Brasil X.509 certificates.
    module IcpCertificate
      OID_SAN = "2.5.29.17"
      OID_ICP_CPF = "2.16.76.1.3.1"
      OID_ICP_CNPJ = "2.16.76.1.3.3"
      WEAK_ALGOS = %w[md2WithRSAEncryption md5WithRSAEncryption sha1WithRSAEncryption ecdsa-with-SHA1 dsaWithSHA1].freeze
      VALID_PURPOSES = %i[any signing client_auth].freeze

      Info = Data.define(
        :kind, :cpf, :cnpj, :subject, :issuer, :serial_number,
        :valid_from, :valid_until, :purposes, :chain_valid,
        :revocation, :status, :failure_reason
      )

      module_function

      def inspect_certificate(cert_pem, intermediates_pem: [], roots_pem: nil, now: nil, purpose: :any)
        unless VALID_PURPOSES.include?(purpose)
          raise Error.new(
            kind: :invalid_argument, function: "icpCertificate.inspect",
            message: "unsupported purpose", rule: "icpCertificate.R5", field: "purpose"
          )
        end

        check_time = parse_now(now)
        cert = parse_cert(cert_pem)
        kind, cpf, cnpj = extract_icp_holder(cert)
        purposes = extract_purposes(cert)
        chain_valid, failure_reason = verify_chain(cert, intermediates_pem, roots_pem, check_time, purpose)

        Info.new(
          kind: kind,
          cpf: cpf,
          cnpj: cnpj,
          subject: cert.subject.to_s,
          issuer: cert.issuer.to_s,
          serial_number: cert.serial.to_s(16),
          valid_from: cert.not_before.utc.strftime("%Y-%m-%d"),
          valid_until: cert.not_after.utc.strftime("%Y-%m-%d"),
          purposes: purposes,
          chain_valid: chain_valid,
          revocation: "not_checked",
          status: chain_valid ? "chain_ok_revocation_unchecked" : "invalid",
          failure_reason: failure_reason
        )
      end

      def parse_now(now)
        return Time.now.utc if now.nil?

        Date.iso8601(now).to_time.utc
      rescue Date::Error, TypeError
        raise Error.new(
          kind: :invalid_argument, function: "icpCertificate.inspect",
          message: "now must be YYYY-MM-DD", rule: "C-SIG-10", field: "now"
        )
      end

      def parse_cert(cert_pem)
        raise TypeError unless cert_pem.is_a?(String) && cert_pem.include?("BEGIN CERTIFICATE")

        OpenSSL::X509::Certificate.new(cert_pem)
      rescue OpenSSL::X509::CertificateError, TypeError
        raise Error.new(
          kind: :invalid_input, function: "icpCertificate.inspect",
          message: "invalid PEM certificate", rule: "icpCertificate.R1"
        )
      end

      def verify_chain(cert, intermediates_pem, roots_pem, check_time, purpose)
        return [false, "weak_algorithm"] if WEAK_ALGOS.include?(cert.signature_algorithm)
        if cert.public_key.is_a?(OpenSSL::PKey::RSA) && cert.public_key.n.num_bits < 2048
          return [false, "weak_algorithm"]
        end
        return [false, "wrong_purpose"] unless matches_purpose?(cert, purpose)
        return [false, "not_yet_valid"] if check_time < cert.not_before.utc
        return [false, "expired"] if check_time > cert.not_after.utc

        store = OpenSSL::X509::Store.new
        store.time = check_time
        (roots_pem || Roots::DEFAULT_PEM).each { |r| store.add_cert(OpenSSL::X509::Certificate.new(r)) }
        intermediates = intermediates_pem.map { |im| OpenSSL::X509::Certificate.new(im) }

        ctx = OpenSSL::X509::StoreContext.new(store, cert, intermediates)
        unless ctx.verify
          code = ctx.error
          return [false, "expired"] if code == OpenSSL::X509::V_ERR_CERT_HAS_EXPIRED
          return [false, "not_yet_valid"] if code == OpenSSL::X509::V_ERR_CERT_NOT_YET_VALID
          if [
            OpenSSL::X509::V_ERR_DEPTH_ZERO_SELF_SIGNED_CERT,
            OpenSSL::X509::V_ERR_SELF_SIGNED_CERT_IN_CHAIN,
            OpenSSL::X509::V_ERR_UNABLE_TO_GET_ISSUER_CERT_LOCALLY
          ].include?(code)
            return [false, "unknown_root"]
          end

          return [false, "invalid_chain"]
        end

        [true, nil]
      rescue OpenSSL::X509::CertificateError, OpenSSL::X509::StoreError
        [false, "invalid_chain"]
      end

      def matches_purpose?(cert, purpose)
        return true if purpose == :any

        ku = ext_value(cert, "keyUsage") || ""
        eku = ext_value(cert, "extendedKeyUsage") || ""
        case purpose
        when :signing
          ku.include?("Digital Signature") || ku.include?("Non Repudiation") || ku.include?("Content Commitment")
        when :client_auth
          ku.include?("Digital Signature") && eku.include?("TLS Web Client Authentication")
        else
          false
        end
      end

      def extract_purposes(cert)
        ku = ext_value(cert, "keyUsage") || ""
        eku = ext_value(cert, "extendedKeyUsage") || ""
        out = []
        out << "digitalSignature" if ku.include?("Digital Signature")
        out << "contentCommitment" if ku.include?("Non Repudiation") || ku.include?("Content Commitment")
        out << "clientAuth" if eku.include?("TLS Web Client Authentication")
        out
      end

      def ext_value(cert, oid)
        ext = cert.extensions.find { |e| e.oid == oid }
        ext&.value
      end

      def extract_icp_holder(cert)
        cpf = nil
        cnpj = nil
        san = cert.extensions.find { |e| e.oid == "subjectAltName" || e.oid == OID_SAN }
        if san
          seq = OpenSSL::ASN1.decode(OpenSSL::ASN1.decode(san.to_der).value.last.value)
          seq.value.each do |elem|
            next unless elem.tag_class == :CONTEXT_SPECIFIC && elem.tag == 0

            oid = elem.value[0].value
            raw = elem.value[1].value[0].value.to_s.strip
            if oid == OID_ICP_CPF && raw.length >= 19
              cand = raw[8, 11]
              cpf = cand if cand.match?(/\A\d{11}\z/)
            elsif oid == OID_ICP_CNPJ && raw.match?(/\A\d{14}\z/)
              cnpj = raw
            end
          end
        end
        return ["eCNPJ", cpf, cnpj] if cnpj
        return ["eCPF", cpf, nil] if cpf

        ["other", nil, nil]
      rescue OpenSSL::ASN1::ASN1Error
        ["other", nil, nil]
      end
    end
  end
end
