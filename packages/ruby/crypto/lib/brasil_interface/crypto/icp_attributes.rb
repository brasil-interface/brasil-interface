# frozen_string_literal: true

require "openssl"
require_relative "algorithms"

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
      OID_CRL_POINTS = "2.5.29.31"
      OID_ICP_CPF = "2.16.76.1.3.1"
      OID_ICP_CNPJ = "2.16.76.1.3.3"
      OID_ICP_CPF_RESP = "2.16.76.1.3.4"
      # icpCertificate.R1: the longest PEM text that is read.
      MAX_PEM_CHARS = 65_536
      PEM_BEGIN = "-----BEGIN CERTIFICATE-----"
      PEM_END = "-----END CERTIFICATE-----"
      # icpCertificate.R1: the most intermediates, and the most characters they can have together.
      MAX_INTERMEDIATES = 128
      SIGNING_EXTENSIONS = %w[basicConstraints extendedKeyUsage keyUsage].freeze
      MAX_INTERMEDIATES_CHARS = 524_288
      # icpCertificate.R2: the types a value can have. Only spaces are dropped around it, and the eight
      # characters before the CPF are printable ASCII, so another one in front never shifts the digits.
      VALUE_TYPES = [
        OpenSSL::ASN1::OctetString, OpenSSL::ASN1::PrintableString,
        OpenSSL::ASN1::UTF8String, OpenSSL::ASN1::IA5String
      ].freeze
      CPF_VALUE = /\A *[\x21-\x7e][\x20-\x7e]{7}([0-9]{11})/n
      CNPJ_VALUE = /\A *([0-9A-Za-z]{12}[0-9]{2}) *\z/n

      module_function

      def read_pem(pem)
        raise OpenSSL::X509::CertificateError, "PEM text too long" if pem.length > MAX_PEM_CHARS

        der = first_block(pem).delete_prefix(PEM_BEGIN).delete_suffix(PEM_END).delete("\r\n\t ").unpack1("m0")
        check_crl_names(der)
        cert = OpenSSL::X509::Certificate.new(der)
        OpenSSL::ASN1.decode(der) # raises for what follows the certificate, which OpenSSL leaves out
        ids = cert.extensions.map(&:oid)
        unless ids == ids.uniq && cert.not_before && cert.not_after
          raise OpenSSL::X509::CertificateError, "an extension twice or no date"
        end

        cert
      end

      # Older versions of OpenSSL copy the name of the issuer once for each nameRelativeToCRLIssuer, so 38 kB take
      # seconds and hundreds of megabytes (CVE-2026-35189). ICP-Brasil uses only full addresses. Raises for such a
      # certificate and for one that cannot be read (icpCertificate.R1).
      def check_crl_names(der)
        # Ruby looks for PEM text inside what it cannot read as DER, and this did not check that certificate.
        raise OpenSSL::X509::CertificateError, "PEM inside a certificate" if der.b.include?("-----BEGIN ")

        signed = OpenSSL::ASN1.decode_all(der).first.value.first.value
        lists = signed.select { |part| part.tag_class == :CONTEXT_SPECIFIC && part.tag == 3 }
        extensions = lists.flat_map { |list| list.value.first.value }
        points = extensions.select { |extension| extension.value.first.oid == OID_CRL_POINTS }
        relative = points.any? do |extension|
          OpenSSL::ASN1.decode(extension.value.last.value).value.any? { |point| relative_crl_name?(point) }
        end
        raise OpenSSL::X509::CertificateError, "a relative CRL name" if relative
      end

      def relative_crl_name?(point)
        point.value.any? { |part| part.tag.zero? && part.value.any? { |name| name.tag == 1 } }
      end

      def first_block(pem)
        start = pem.index("-----BEGIN ")
        finish = pem.index(PEM_END, start || 0)
        block = pem[start...(finish + PEM_END.length)] if start && finish
        unless block&.start_with?(PEM_BEGIN) && block.rindex("-----BEGIN ").zero?
          raise OpenSSL::X509::CertificateError, "the first PEM block is not a certificate"
        end

        block
      end

      # One that cannot be read, or with an algorithm outside the list of icpCertificate.R3, is left out.
      def parse_optional_certs(pems)
        pems.filter_map do |pem|
          cert = read_pem(pem)
          cert if readable_policies?(cert) && Algorithms.allowed?(cert)
        rescue StandardError, SystemStackError # deep nesting, in a Thread or a Fiber
          nil
        end
      end

      # OpenSSL fails the whole chain on one it cannot read, also when a good copy of the CA is next to it.
      def readable_policies?(cert)
        policies = cert.extensions.find { |e| e.oid == "certificatePolicies" }
        policies.nil? || OpenSSL::ASN1.decode(policies.value_der).is_a?(OpenSSL::ASN1::Sequence)
      end

      def matches_purpose?(cert, purposes, purpose)
        return true if purpose == :any

        if purpose == :signing
          return (purposes.include?("digitalSignature") || purposes.include?("contentCommitment")) &&
              !ca_or_website?(cert)
        end
        return purposes.include?("digitalSignature") && purposes.include?("clientAuth") if purpose == :client_auth

        false
      end

      # Certificates that icpCertificate.R5 keeps out of signing. An extension that cannot be read counts as one: OpenSSL
      # does not tell of data after it, but decode raises.
      def ca_or_website?(cert)
        cert.extensions.each { |e| OpenSSL::ASN1.decode(e.value_der) if SIGNING_EXTENSIONS.include?(e.oid) }
        (ext_value(cert, "basicConstraints") || "").include?("CA:TRUE") ||
          (ext_value(cert, "extendedKeyUsage") || "").include?("TLS Web Server Authentication")
      rescue StandardError, SystemStackError # also ArgumentError and OpenSSLError, for a bad date or number
        true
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
        seq.is_a?(OpenSSL::ASN1::Sequence) ? parse_other_names(seq.value) : [nil, nil]
      end

      def parse_other_names(entries)
        found = {}
        entries.each do |elem|
          next unless elem.tag_class == :CONTEXT_SPECIFIC && elem.tag.zero?

          oid, wrap = elem.value
          next unless oid.is_a?(OpenSSL::ASN1::ObjectId) && wrap&.value.is_a?(Array)

          value = match_oid(oid.oid, string_value(wrap.value[0]))
          found[oid.oid] = value if value
        end
        [found[OID_ICP_CPF] || found[OID_ICP_CPF_RESP], found[OID_ICP_CNPJ]]
      end

      # The content of a value, or "" for a type R2 does not allow.
      def string_value(node)
        VALUE_TYPES.include?(node.class) ? node.value.b : ""
      end

      def match_oid(oid, raw)
        if [OID_ICP_CPF, OID_ICP_CPF_RESP].include?(oid)
          raw[CPF_VALUE, 1]
        elsif oid == OID_ICP_CNPJ
          raw[CNPJ_VALUE, 1]&.upcase
        end
      end
    end
  end
end
