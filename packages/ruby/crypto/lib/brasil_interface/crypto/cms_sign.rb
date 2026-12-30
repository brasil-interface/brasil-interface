# frozen_string_literal: true

require "openssl"
require_relative "icp_certificate"

module BrasilInterface
  module Crypto
    module CmsSign
      MAX_PFX_BYTES = 262_144
      MAX_PASSWORD_BYTES = 1_024
      ALLOWED_HASHES = %w[SHA-256].freeze

      Signature = Data.define(:signature, :format, :hash_algorithm, :signer_subject, :signer_serial_number)

      def self.sign(content:, pfx:, password:, hash_algorithm: "SHA-256")
        validate_inputs!(content, pfx, password, hash_algorithm)
        p12 = parse_pkcs12!(pfx, password)
        check_key_strength!(p12.key)

        flags = OpenSSL::PKCS7::DETACHED | OpenSSL::PKCS7::BINARY
        begin
          p7 = OpenSSL::PKCS7.sign(p12.certificate, p12.key, content, p12.ca_certs || [], flags)
        rescue
          raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "pfx", rule: "cmsSign.R5", message: "failed to sign CMS payload")
        end
        Signature.new(
          signature: p7.to_der,
          format: "cms_detached_der",
          hash_algorithm: hash_algorithm,
          signer_subject: format_name(p12.certificate.subject),
          signer_serial_number: p12.certificate.serial.to_i.to_s(16)
        )
      end

      def self.validate_inputs!(content, pfx, password, hash_algorithm)
        if content.nil? || content.bytesize == 0
          raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "content", rule: "cmsSign.R1", message: "content must not be empty")
        end
        if pfx.nil? || pfx.bytesize == 0
          raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "pfx", rule: "cmsSign.R1", message: "pfx must not be empty")
        end
        if pfx.bytesize > MAX_PFX_BYTES
          raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "pfx", rule: "cmsSign.R1", message: "pfx exceeds maximum size")
        end
        if password.nil?
          raise Error.new(kind: :invalid_argument, function: "cmsSign.sign", field: "password", rule: "cmsSign.R1", message: "password must not be nil")
        end
        if password.bytesize > MAX_PASSWORD_BYTES
          raise Error.new(kind: :invalid_argument, function: "cmsSign.sign", field: "password", rule: "cmsSign.R1", message: "password exceeds maximum size")
        end
        unless ALLOWED_HASHES.include?(hash_algorithm)
          raise Error.new(kind: :invalid_argument, function: "cmsSign.sign", field: "hash_algorithm", rule: "cmsSign.R4", message: "unsupported hash algorithm")
        end
      end
      private_class_method :validate_inputs!

      def self.parse_pkcs12!(pfx, password)
        p12 = OpenSSL::PKCS12.new(pfx, password)
        if p12.key.nil? || p12.certificate.nil?
          raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "pfx", rule: "cmsSign.R2", message: "PKCS#12 missing key or certificate")
        end
        p12
      rescue
        raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "pfx", rule: "cmsSign.R2", message: "failed to open PKCS#12 container")
      end
      private_class_method :parse_pkcs12!

      def self.check_key_strength!(key)
        unless key.is_a?(OpenSSL::PKey::RSA) && key.n.num_bits >= 2048
          raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "pfx", rule: "cmsSign.R3", message: "signing key must be RSA >= 2048 bits")
        end
      end
      private_class_method :check_key_strength!

      def self.escape_rfc4514(value)
        s = value.to_s.gsub(/([\\,+"<>;])/, '\\\\\1')
        s = "\\#{s}" if s.start_with?(" ", "#")
        s = "#{s[0..-2]}\\ " if s.end_with?(" ") && !s.end_with?("\\ ")
        s
      end
      private_class_method :escape_rfc4514

      def self.format_name(name)
        name.to_a.reverse.map { |k, v, _| "#{k}=#{escape_rfc4514(v)}" }.join(",")
      end
      private_class_method :format_name
    end
  end
end
