# frozen_string_literal: true

require "openssl"

# Certificates made in each run. Every name and key is invented.
module InventedCertificates
  module_function

  # A certificate and its key, signed by an issuer (another such pair), or by itself.
  def issue(name, issuer = nil, host: nil, key: OpenSSL::PKey::EC.generate("prime256v1"))
    certificate = OpenSSL::X509::Certificate.new
    certificate.version = 2
    certificate.serial = Random.rand(1..(2**62))
    certificate.subject = OpenSSL::X509::Name.new([["CN", name]])
    certificate.issuer = (issuer&.first || certificate).subject
    certificate.not_before = Time.now - 60
    certificate.not_after = Time.now + 86_400
    certificate.public_key = key
    extensions = OpenSSL::X509::ExtensionFactory.new
    certificate.add_extension(extensions.create_extension("basicConstraints", "CA:#{name.end_with?("CA").to_s.upcase}", true))
    certificate.add_extension(extensions.create_extension("subjectAltName", "IP:#{host}")) if host
    signer = issuer&.last || key
    # Ed25519 has no digest of its own.
    [certificate.sign(signer, ("SHA256" unless signer.oid == "ED25519")), key]
  end

  # The PEM of a P-256 key with the last bit of its private value changed, and its public value as it was.
  def damaged_key(key)
    der = key.private_to_der
    last = der.index("\x04\x20".b) + 33
    der.setbyte(last, der.getbyte(last) ^ 1)
    pem_of("PRIVATE KEY", der)
  end

  # The PEM of a DER with the first bytes `old`, at or after `start`, changed. Both are in hex.
  def damaged(der, old, new, start = 0, label: "CERTIFICATE")
    der = der.dup
    old, new = [old, new].map { |hex| [hex].pack("H*") }
    der[der.index(old, start) || raise("not there"), old.bytesize] = new
    pem_of(label, der)
  end

  def pem_of(label, der)
    "-----BEGIN #{label}-----\n#{[der].pack("m48")}-----END #{label}-----\n"
  end
end
