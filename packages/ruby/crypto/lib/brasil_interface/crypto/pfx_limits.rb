# frozen_string_literal: true

require "openssl"

module BrasilInterface
  module Crypto
    # What a .pfx asks for, read before any key is derived from its password (cmsSign.R2).
    module PfxLimits
      MAX_KDF_ITERATIONS = 600_000
      MAX_TOTAL_KDF_ITERATIONS = 2_000_000
      DATA = "1.2.840.113549.1.7.1"
      ENCRYPTED_DATA = "1.2.840.113549.1.7.6"
      PBES2 = "1.2.840.113549.1.5.13"
      PBKDF2 = "1.2.840.113549.1.5.12"
      PBMAC1 = "1.2.840.113549.1.5.14"
      KEY_BAG = "1.2.840.113549.1.12.10.1.1"
      SHROUDED_KEY_BAG = "1.2.840.113549.1.12.10.1.2"
      OTHER_BAGS = %w[1.2.840.113549.1.12.10.1.3 1.2.840.113549.1.12.10.1.4 1.2.840.113549.1.12.10.1.5].freeze

      # Whether the counts are within the caps and no second private key is in sight. False when malformed.
      def self.within?(pfx)
        _version, auth_safe, mac = OpenSSL::ASN1.decode(pfx).value
        # PBMAC1 has a count of its own, and the libraries differ on it.
        return false if mac.value[0].value[0].value[0].oid == PBMAC1

        counts = [mac.value[2] ? mac.value[2].value.to_i : 1]
        keys = 0
        OpenSSL::ASN1.decode(data_of(auth_safe)).value.each do |info|
          if info.value[0].oid == ENCRYPTED_DATA
            counts << iterations(info.value[1].value[0].value[1].value[1])
            next
          end
          OpenSSL::ASN1.decode(data_of(info)).value.each do |bag|
            id = bag.value[0].oid
            if id == SHROUDED_KEY_BAG
              counts << iterations(bag.value[1].value[0].value[0])
            elsif id != KEY_BAG && !OTHER_BAGS.include?(id)
              return false
            end
            keys += 1 unless OTHER_BAGS.include?(id)
          end
        end
        keys <= 1 && counts.all? { |n| n.between?(1, MAX_KDF_ITERATIONS) } && counts.sum <= MAX_TOTAL_KDF_ITERATIONS
      rescue OpenSSL::OpenSSLError, NoMethodError, TypeError, ArgumentError, SystemStackError
        false
      end

      # The bytes of a ContentInfo of type data.
      def self.data_of(info)
        raise ArgumentError unless info.value[0].oid == DATA

        octets(info.value[1].value[0])
      end
      private_class_method :data_of

      # BER allows an OCTET STRING in parts. OpenSSL also joins parts of other types, and would read other bytes than these.
      def self.octets(node)
        raise ArgumentError unless node.tag == OpenSSL::ASN1::OCTET_STRING && node.tag_class == :UNIVERSAL

        node.value.is_a?(Array) ? node.value.map { |part| octets(part) }.join : node.value
      end
      private_class_method :octets

      def self.iterations(algorithm)
        oid, parameters = algorithm.value
        return parameters.value[1].value.to_i unless oid.oid == PBES2

        kdf, kdf_parameters = parameters.value[0].value
        raise ArgumentError unless kdf.oid == PBKDF2

        kdf_parameters.value[1].value.to_i
      end
      private_class_method :iterations
    end
  end
end
