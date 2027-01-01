# frozen_string_literal: true

require "openssl"

module BrasilInterface
  module Apis
    # The company's certificate and key, and the TLS options that show them to the server (receivedInvoice.R1, R2, R10).
    # They go from memory to OpenSSL.
    module ClientCertificate
      RULE = "receivedInvoice.R2"
      # A block of PEM, from its BEGIN to its own END, with no other BEGIN between them.
      BLOCK = /-----BEGIN ([A-Z0-9 ]+)-----[^-]*+(?:-(?!----BEGIN |----END \1-----)[^-]*+)*+-----END \1-----/n

      module_function

      # The certificates in PEM, in their order, or invalid_argument.
      def certificates_of(fn, field, rule, pem)
        certificates = blocks_of(pem, "CERTIFICATE").map { |block| certificate_of(block) }
        return certificates.compact if certificates.any? && certificates.all?

        raise ApiError.bad_argument(fn, field, rule, "#{field} must be certificates in PEM")
      end

      # The one store of the roots of a fake server, or invalid_argument.
      def store_of(fn, pem)
        OpenSSL::X509::Store.new.tap do |store|
          certificates_of(fn, "serverCaPem", "receivedInvoice.R1", pem).each { |root| store.add_cert(root) }
        end
      end

      # The key, or invalid_argument for one that is encrypted or cannot be read.
      def key_of(fn, pem)
        blocks_of(pem, "PRIVATE KEY").first.then { |block| block && private_key_of(block) } ||
          raise(ApiError.bad_argument(fn, "privateKeyPem", RULE, "privateKeyPem must be a key in PEM, not encrypted"))
      end

      # The blocks whose label ends so, or none when a block does not end. Bytes: the text around them may be in any encoding.
      def blocks_of(pem, label)
        text = pem.is_a?(String) ? pem.b : ""
        return [] if text.gsub(BLOCK, " ").include?("-----BEGIN ")

        text.to_enum(:scan, BLOCK).filter_map { $&.to_s if $1.to_s.end_with?(label) }
      end

      # The certificate of a block, or nil. One with headers is encrypted, and OpenSSL would ask for its password on the terminal.
      def certificate_of(block)
        return nil if block.include?(":")

        # OpenSSL reads the public key only when asked.
        OpenSSL::X509::Certificate.new(block).tap(&:public_key)
      rescue OpenSSL::OpenSSLError
        nil
      end

      # The key of a block, or nil. With a password given, OpenSSL does not ask for one on the terminal. An empty one would
      # open a key whose password is empty.
      def private_key_of(block)
        return nil if block.include?("ENCRYPTED")

        # A block can call a public key a private one: that one has no private form.
        OpenSSL::PKey.read(block, "not encrypted").tap(&:private_to_der)
      rescue OpenSSL::OpenSSLError
        nil
      end

      # The options of Net::HTTP for the TLS of the company, whose certificate is the first. The server is always checked,
      # against `store` alone or the roots of the platform.
      def tls_options(fn, certificates, key, store)
        company = certificates.fetch(0)
        chain = certificates.drop(1)
        raise ApiError.bad_argument(fn, "privateKeyPem", RULE, "privateKeyPem is not the key of certificatePem") unless signs_for?(company, key)
        raise ApiError.bad_argument(fn, "certificatePem", RULE, "certificatePem is refused by OpenSSL") unless accepted?(company, key, chain)

        {cert: company, key:, extra_chain_cert: chain, cert_store: store, min_version: :TLS1_2,
         **Http::CHECKED}.compact
      end

      # Whether the key signs for the certificate. OpenSSL's own check compares the public parts alone.
      def signs_for?(certificate, key)
        # nil is the digest that OpenSSL has for the kind of key: Ed25519 and Ed448 have none.
        certificate.public_key.verify(nil, key.sign(nil, RULE), RULE)
      rescue OpenSSL::OpenSSLError
        false
      end

      # Whether the TLS takes the certificates. It refuses one with a weak key, and one of the chain only this way.
      def accepted?(certificate, key, chain)
        !!OpenSSL::SSL::SSLContext.new.add_certificate(certificate, key, chain)
      rescue OpenSSL::SSL::SSLError
        false
      end
    end
  end
end
