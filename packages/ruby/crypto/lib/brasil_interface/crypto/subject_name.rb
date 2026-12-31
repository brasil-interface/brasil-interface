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
      TEXT_ENCODINGS = {
        OpenSSL::ASN1::UTF8STRING => Encoding::UTF_8,
        OpenSSL::ASN1::PRINTABLESTRING => Encoding::US_ASCII,
        OpenSSL::ASN1::IA5STRING => Encoding::US_ASCII
      }.freeze

      def self.format(name)
        rdns = OpenSSL::ASN1.decode(name.to_der).value
        rdns.reverse.map { |rdn| rdn.value.map { |attr| format_attribute(*attr.value) }.join("+") }.join(",")
      end

      def self.format_attribute(type, value)
        name = NAMES[type.oid]
        encoding = TEXT_ENCODINGS[value.tag] if value.tag_class == :UNIVERSAL && value.value.is_a?(String)
        if name && encoding
          text = value.value.dup.force_encoding(encoding)
          return "#{name}=#{escape(text.encode(Encoding::UTF_8))}" if text.valid_encoding?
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
