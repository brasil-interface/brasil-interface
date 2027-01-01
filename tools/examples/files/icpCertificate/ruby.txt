require "brasil_interface/crypto/icp_certificate"

info = BrasilInterface::Crypto::IcpCertificate.inspect_certificate(
  File.read("certificate.pem"),
  intermediates_pem: [File.read("intermediate.pem")],
  purpose: :signing
)
puts "#{info.kind} #{info.status} #{info.failure_reason}"
