# frozen_string_literal: true

require "openssl"
require_relative "icp_certificate"
require_relative "pfx_limits"
require_relative "subject_name"

module BrasilInterface
  module Crypto
    module CmsSign
      MAX_PFX_BYTES = 262_144
      MAX_PASSWORD_BYTES = 1_024
      OLD_FORMAT = "this .pfx uses an old encryption format that this OpenSSL cannot open; convert it with: " \
        "openssl pkcs12 -legacy -in old.pfx -nodes | openssl pkcs12 -export -out new.pfx"
      ALLOWED_HASHES = %w[SHA-256].freeze

      Signature = Data.define(:signature, :format, :hash_algorithm, :signer_subject, :signer_serial_number)

      # Signs the content with an A1 .pfx and returns a detached CMS signature in DER.
      #
      # It signs with an expired certificate too, and does not check revocation (cmsSign.R6). Check the
      # certificate first with IcpCertificate.inspect_certificate. It takes the certificate as PEM:
      # `openssl pkcs12 -in a1.pfx -clcerts -nokeys -out cert.pem`
      #
      #   info = IcpCertificate.inspect_certificate(cert_pem, intermediates_pem: chain, purpose: :signing)
      #   raise info.failure_reason unless info.chain_valid # such as "expired"
      #   signed = CmsSign.sign(content: content, pfx: pfx, password: password)
      def self.sign(content:, pfx:, password:, hash_algorithm: "SHA-256")
        hash_algorithm = "SHA-256" if hash_algorithm.nil?
        validate_inputs!(content, pfx, password, hash_algorithm)
        p12 = parse_pkcs12!(pfx, password)
        check_key_strength!(p12.key)

        subject = subject_of!(p12.certificate)
        flags = OpenSSL::PKCS7::DETACHED | OpenSSL::PKCS7::BINARY
        begin
          p7 = OpenSSL::PKCS7.sign(p12.certificate, p12.key, content, p12.ca_certs || [], flags)
          # A damaged key signs too, and nobody can check that signature.
          p7.verify([p12.certificate], OpenSSL::X509::Store.new, content, flags | OpenSSL::PKCS7::NOVERIFY) || raise(p7.error_string)
        rescue
          raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "pfx", rule: "cmsSign.R2", message: "failed to sign CMS payload")
        end
        Signature.new(
          signature: p7.to_der,
          format: "cms_detached_der",
          hash_algorithm: hash_algorithm,
          signer_subject: subject,
          signer_serial_number: p12.certificate.serial.to_i.to_s(16)
        )
      end

      def self.validate_inputs!(content, pfx, password, hash_algorithm)
        {"content" => content, "pfx" => pfx}.each do |field, value|
          next if value.nil? || value.is_a?(String)

          raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: field, rule: "cmsSign.R1", message: "#{field} must be a String of bytes")
        end
        if content.nil? || content.bytesize == 0
          raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "content", rule: "cmsSign.R1", message: "content must not be empty")
        end
        if pfx.nil? || pfx.bytesize == 0
          raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "pfx", rule: "cmsSign.R1", message: "pfx must not be empty")
        end
        if pfx.bytesize > MAX_PFX_BYTES
          raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "pfx", rule: "cmsSign.R1", message: "pfx exceeds maximum size")
        end
        unless password.is_a?(String)
          raise Error.new(kind: :invalid_argument, function: "cmsSign.sign", field: "password", rule: "cmsSign.R1", message: "password must be a String")
        end
        if password.bytesize > MAX_PASSWORD_BYTES
          raise Error.new(kind: :invalid_argument, function: "cmsSign.sign", field: "password", rule: "cmsSign.R1", message: "password exceeds maximum size")
        end
        if password.b.include?("\0")
          raise Error.new(kind: :invalid_argument, function: "cmsSign.sign", field: "password", rule: "cmsSign.R1", message: "password must not have a NUL character")
        end
        unless ALLOWED_HASHES.include?(hash_algorithm)
          raise Error.new(kind: :invalid_argument, function: "cmsSign.sign", field: "hashAlgorithm", rule: "cmsSign.R4", message: "unsupported hash algorithm")
        end
      end
      private_class_method :validate_inputs!

      def self.parse_pkcs12!(pfx, password)
        unless PfxLimits.within?(pfx)
          raise pfx_error("PKCS#12 container is malformed, has more than one private key or asks for too many iterations")
        end
        p12 = open_pkcs12!(pfx, password)
        if p12.key.nil? || p12.certificate.nil?
          raise pfx_error("PKCS#12 missing key or certificate")
        end
        check_crl_names!([p12.certificate, *p12.ca_certs])
        p12
      end
      private_class_method :parse_pkcs12!

      def self.check_crl_names!(certificates)
        certificates.each { |certificate| IcpAttributes.check_crl_names(certificate.to_der) }
      rescue StandardError, SystemStackError # deep nesting, in a Thread or a Fiber
        raise pfx_error("PKCS#12 has a certificate that cannot be read")
      end
      private_class_method :check_crl_names!

      # OpenSSL 3 keeps RC2, used by old .pfx files, in its "legacy" provider. It is loaded only for
      # such a file, after the password was checked, and unloaded right after.
      def self.open_pkcs12!(pfx, password)
        OpenSSL::PKCS12.new(pfx, password)
      rescue OpenSSL::PKCS12::PKCS12Error => e
        raise pfx_error("failed to open PKCS#12 container") unless e.message.include?("unsupported")

        with_legacy_provider { OpenSSL::PKCS12.new(pfx, password) }
      end
      private_class_method :open_pkcs12!

      def self.with_legacy_provider
        begin
          legacy = OpenSSL::Provider.load("legacy")
        rescue OpenSSL::Provider::ProviderError
          raise pfx_error(OLD_FORMAT)
        end
        begin
          yield
        rescue OpenSSL::PKCS12::PKCS12Error => e
          raise pfx_error(e.message.include?("unsupported") ? OLD_FORMAT : "failed to open PKCS#12 container")
        ensure
          legacy.unload
        end
      end
      private_class_method :with_legacy_provider

      def self.subject_of!(certificate)
        SubjectName.format(certificate.subject)
      rescue
        raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "pfx", rule: "cmsSign.R5", message: "certificate subject is malformed")
      end
      private_class_method :subject_of!

      def self.pfx_error(message)
        Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "pfx", rule: "cmsSign.R2", message: message)
      end
      private_class_method :pfx_error

      def self.check_key_strength!(key)
        unless key.is_a?(OpenSSL::PKey::RSA) && key.n.num_bits >= 2048
          raise Error.new(kind: :invalid_input, function: "cmsSign.sign", field: "pfx", rule: "cmsSign.R3", message: "signing key must be RSA >= 2048 bits")
        end
      end
      private_class_method :check_key_strength!
    end
  end
end
