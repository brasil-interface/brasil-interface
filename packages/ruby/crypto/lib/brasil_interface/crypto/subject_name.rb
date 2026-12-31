# frozen_string_literal: true

require "openssl"

module BrasilInterface
  module Crypto
    # Formats a certificate subject as cmsSign.R5 says.
    module SubjectName
      # RFC 4514 section 3. Any other attribute is written as its dotted OID.
      NAMES = {
        "2.5.4.3" => "CN",
        "2.5.4.6" => "C",
        "2.5.4.7" => "L",
        "2.5.4.8" => "ST",
        "2.5.4.9" => "STREET",
        "2.5.4.10" => "O",
        "2.5.4.11" => "OU",
        "0.9.2342.19200300.100.1.1" => "UID",
        "0.9.2342.19200300.100.1.25" => "DC"
      }.freeze
      TEXT_TAGS = [
        OpenSSL::ASN1::UTF8STRING, OpenSSL::ASN1::PRINTABLESTRING, OpenSSL::ASN1::IA5STRING
      ].freeze

      def self.format(name)
        rdns = OpenSSL::ASN1.decode(name.to_der).value
        rdns.reverse.map { |rdn| rdn.value.map { |attr| format_attribute(*attr.value) }.join("+") }.join(",")
      end

      def self.format_attribute(type, value)
        name = NAMES[type.oid]
        if name && TEXT_TAGS.include?(value.tag)
          text = value.value.dup.force_encoding(Encoding::UTF_8)
          return "#{name}=#{escape(text)}" if text.valid_encoding?
        end
        "#{name || type.oid}=##{value.to_der.unpack1("H*")}"
      end
      private_class_method :format_attribute

      # RFC 4514 section 2.4.
      def self.escape(value)
        value.gsub(/[\\,+"<>;]|\A[ #]| \z/) { |ch| "\\#{ch}" }.gsub("\0", "\\\\00")
      end
      private_class_method :escape
    end
  end
end
