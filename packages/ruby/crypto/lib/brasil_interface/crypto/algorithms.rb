# frozen_string_literal: true

require "openssl"

module BrasilInterface
  module Crypto
    # The signature algorithms and keys a certificate chain may use (icpCertificate.R3). It is a list of what passes,
    # read from the certificate itself, because OpenSSL has many names for one algorithm.
    module Algorithms
      RSA = "1.2.840.113549.1.1.1"
      RSA_PSS = "1.2.840.113549.1.1.10"
      MGF1 = "1.2.840.113549.1.1.8"
      EC = "1.2.840.10045.2.1"
      # SHA-256, SHA-384 and SHA-512, with RSA PKCS #1 v1.5 and with ECDSA.
      SIGNATURES = %w[
        1.2.840.113549.1.1.11 1.2.840.113549.1.1.12 1.2.840.113549.1.1.13
        1.2.840.10045.4.3.2 1.2.840.10045.4.3.3 1.2.840.10045.4.3.4
      ].freeze
      HASHES = %w[2.16.840.1.101.3.4.2.1 2.16.840.1.101.3.4.2.2 2.16.840.1.101.3.4.2.3].freeze
      CURVES = %w[1.2.840.10045.3.1.7 1.3.132.0.34 1.3.132.0.35].freeze
      RSA_BITS = (2048..8192)
      RSA_EXPONENTS = (3..4_294_967_295)

      module_function

      def allowed?(cert)
        signature_allowed?(cert) && key_allowed?(cert)
      end

      def signature_allowed?(cert)
        tbs, algorithm = OpenSSL::ASN1.decode(cert.to_der).value
        raise OpenSSL::ASN1::ASN1Error, "two signature algorithms" if algorithm.to_der != fields(tbs)[1].to_der

        name, params = algorithm.value
        SIGNATURES.include?(name.oid) || (name.oid == RSA_PSS && pss_allowed?(params))
      end

      def key_allowed?(cert)
        algorithm, key = fields(OpenSSL::ASN1.decode(cert.to_der).value[0])[5].value
        name, params = algorithm.value
        case name.oid
        when RSA, RSA_PSS then rsa_allowed?(OpenSSL::ASN1.decode(key.value))
        when EC then params.is_a?(OpenSSL::ASN1::ObjectId) && CURVES.include?(params.oid)
        else false
        end
      end

      # The fields of a TBSCertificate from the serial number on; the version before it is optional.
      def fields(tbs)
        (tbs.value[0].tag_class == :CONTEXT_SPECIFIC) ? tbs.value.drop(1) : tbs.value
      end

      # A field that is not there has SHA-1 as its default.
      def pss_allowed?(params)
        by_tag = params.value.to_h { |field| [field.tag, field.value[0]] }
        hash, mask = by_tag.values_at(0, 1)
        return false unless hash && mask && mask.value[0].oid == MGF1

        HASHES.include?(hash.value[0].oid) && HASHES.include?(mask.value[1].value[0].oid)
      end

      def rsa_allowed?(key)
        modulus, exponent = key.value.map(&:value)
        RSA_BITS.cover?(modulus.num_bits) && RSA_EXPONENTS.cover?(exponent.to_i) && exponent.to_i.odd?
      end
    end
  end
end
