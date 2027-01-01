alias BrasilInterface.Crypto.IcpCertificate

{:ok, info} =
  IcpCertificate.inspect_certificate(File.read!("certificate.pem"),
    intermediates_pem: [File.read!("intermediate.pem")],
    purpose: :signing
  )

IO.puts("#{info.kind} #{info.status} #{info.failure_reason}")
