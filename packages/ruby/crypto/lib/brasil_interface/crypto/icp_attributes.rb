# frozen_string_literal: true

require "openssl"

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

    # Helpers for extracting ICP-Brasil SAN OIDs and key-usage purposes.
    module IcpAttributes
      OID_SAN = "2.5.29.17"
      OID_ICP_CPF = "2.16.76.1.3.1"
      OID_ICP_CNPJ = "2.16.76.1.3.3"
      OID_ICP_CPF_RESP = "2.16.76.1.3.4"

      module_function

      def parse_optional_certs(pems)
        pems.filter_map do |pem|
          OpenSSL::X509::Certificate.new(pem)
        rescue OpenSSL::X509::CertificateError
          nil
        end
      end

      def matches_purpose?(cert, purpose)
        return true if purpose == :any

        purposes = extract_purposes(cert)
        return purposes.include?("digitalSignature") || purposes.include?("contentCommitment") if purpose == :signing
        return purposes.include?("digitalSignature") && purposes.include?("clientAuth") if purpose == :client_auth

        false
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
        cert.extensions.find { |e| e.oid == oid }&.value
      end

      def extract_holder(cert)
        cpf, cnpj = scan_san_entries(cert)
        return ["eCNPJ", cpf, cnpj] if cnpj
        return ["eCPF", cpf, nil] if cpf

        ["other", nil, nil]
      rescue OpenSSL::ASN1::ASN1Error
        ["other", nil, nil]
      end

      def scan_san_entries(cert)
        san = cert.extensions.find { |e| %w[subjectAltName 2.5.29.17].include?(e.oid) }
        return [nil, nil] unless san

        seq = OpenSSL::ASN1.decode(OpenSSL::ASN1.decode(san.to_der).value.last.value)
        parse_other_names(seq.value)
      end

      def parse_other_names(entries)
        found = {}
        entries.each do |elem|
          next unless elem.tag_class == :CONTEXT_SPECIFIC && elem.tag.zero?

          oid = elem.value[0].value
          value = match_oid(oid, elem.value[1].value[0].value.to_s.strip)
          found[oid] = value if value
        end
        [found[OID_ICP_CPF] || found[OID_ICP_CPF_RESP], found[OID_ICP_CNPJ]]
      end

      def match_oid(oid, raw)
        if [OID_ICP_CPF, OID_ICP_CPF_RESP].include?(oid) && raw.length >= 19
          cand = raw[8, 11]
          cand if cand.match?(/\A\d{11}\z/)
        elsif oid == OID_ICP_CNPJ
          up = raw.upcase
          up if up.match?(/\A[0-9A-Z]{12}\d{2}\z/)
        end
      end
    end
  end
end
