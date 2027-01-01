using BrasilInterface.Crypto;

var info = IcpCertificate.Inspect(
    File.ReadAllText("certificate.pem"),
    new IcpCertificateOptions
    {
        IntermediatesPem = [File.ReadAllText("intermediate.pem")],
        Purpose = CertificatePurpose.Signing,
    });
Console.WriteLine($"{info.Kind} {info.Status} {info.FailureReason}");
