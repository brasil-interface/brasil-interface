using System.Diagnostics;
using System.Formats.Asn1;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.Json;
using Xunit;

namespace BrasilInterface.Crypto.Tests;

public sealed class IcpCertificateTests
{
    private static (string CaPem, string LeafPem) MakeChain(
        DateTimeOffset notBefore, DateTimeOffset notAfter,
        X509KeyUsageFlags ku, string? ekuOid, string? icpOid, string? icpVal)
    {
        using var caKey = RSA.Create(2048);
        var caReq = new CertificateRequest("CN=TEST-ONLY ICP-Brasil Root", caKey, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        caReq.CertificateExtensions.Add(new X509BasicConstraintsExtension(true, false, 0, true));
        caReq.CertificateExtensions.Add(new X509KeyUsageExtension(X509KeyUsageFlags.KeyCertSign | X509KeyUsageFlags.CrlSign, true));
        using var ca = caReq.CreateSelfSigned(new DateTimeOffset(2020, 1, 1, 0, 0, 0, TimeSpan.Zero), new DateTimeOffset(2035, 1, 1, 0, 0, 0, TimeSpan.Zero));

        using var leafKey = RSA.Create(2048);
        var leafReq = new CertificateRequest("CN=TEST-ONLY Holder", leafKey, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        leafReq.CertificateExtensions.Add(new X509KeyUsageExtension(ku, true));
        if (ekuOid is not null)
        {
            leafReq.CertificateExtensions.Add(new X509EnhancedKeyUsageExtension(new OidCollection { new(ekuOid) }, false));
        }
        if (icpOid is not null && icpVal is not null)
        {
            var writer = new AsnWriter(AsnEncodingRules.DER);
            using (writer.PushSequence())
            {
                using (writer.PushSequence(new Asn1Tag(TagClass.ContextSpecific, 0, true)))
                {
                    writer.WriteObjectIdentifier(icpOid);
                    using (writer.PushSequence(new Asn1Tag(TagClass.ContextSpecific, 0, true)))
                    {
                        writer.WriteOctetString(Encoding.UTF8.GetBytes(icpVal));
                    }
                }
            }
            leafReq.CertificateExtensions.Add(new X509Extension("2.5.29.17", writer.Encode(), false));
        }
        using var leaf = leafReq.Create(ca, notBefore, notAfter, new byte[] { 1, 2, 3, 4 });
        return (ca.ExportCertificatePem(), leaf.ExportCertificatePem());
    }

    [Fact]
    public void InspectValidECpf()
    {
        var (caPem, leafPem) = MakeChain(
            new DateTimeOffset(2025, 1, 1, 0, 0, 0, TimeSpan.Zero),
            new DateTimeOffset(2028, 1, 1, 0, 0, 0, TimeSpan.Zero),
            X509KeyUsageFlags.DigitalSignature,
            "1.3.6.1.5.5.7.3.2",
            "2.16.76.1.3.1",
            "010119901234567890900000000000");

        var info = IcpCertificate.Inspect(leafPem, new IcpCertificateOptions
        {
            RootsPem = new[] { caPem },
            Now = "2026-06-01",
            Purpose = CertificatePurpose.Signing,
        });

        Assert.Equal("eCPF", info.Kind);
        Assert.Equal("12345678909", info.Cpf);
        Assert.True(info.ChainValid);
        Assert.Equal("chain_ok_revocation_unchecked", info.Status);
        Assert.Equal("not_checked", info.Revocation);
    }

    [Theory]
    [InlineData("hostile-chains.json")]
    [InlineData("hostile-chains-signed.json")]
    public void HostileChainsEndFast(string file)
    {
        var path = Path.Combine(
            AppContext.BaseDirectory, "../../../../../../../../spec/domains/icpCertificate", file);
        using var doc = JsonDocument.Parse(File.ReadAllText(path));
        var root = doc.RootElement.GetProperty("root").GetString()!;
        foreach (var set in doc.RootElement.GetProperty("sets").EnumerateArray())
        {
            var intermediates = set.GetProperty("intermediates").EnumerateArray().Select(x => x.GetString()!).ToList();
            foreach (var roots in new[] { Array.Empty<string>(), new[] { root } })
            {
                var watch = Stopwatch.StartNew();
                var info = IcpCertificate.Inspect(set.GetProperty("leaf").GetString()!, new IcpCertificateOptions
                {
                    IntermediatesPem = intermediates,
                    RootsPem = roots,
                    Now = doc.RootElement.GetProperty("now").GetString(),
                });
                Assert.True(watch.Elapsed < TimeSpan.FromSeconds(2));
                Assert.False(info.ChainValid);
                Assert.True(info.FailureReason is "invalid_chain" or "unknown_root", info.FailureReason);
            }
        }
    }

    [Fact]
    public void ManyHostileCasGiveAFailure()
    {
        var path = Path.Combine(
            AppContext.BaseDirectory, "../../../../../../../../spec/domains/icpCertificate/hostile-chains-signed.json");
        using var doc = JsonDocument.Parse(File.ReadAllText(path));
        var set = doc.RootElement.GetProperty("sets")[0];
        var cas = set.GetProperty("intermediates").EnumerateArray().Select(x => x.GetString()!).ToList();
        var copies = Enumerable.Range(0, 128).Select(i =>
        {
            using var ca = X509Certificate2.CreateFromPem(cas[i % cas.Count]);
            var der = ca.RawData;
            der[14] = (byte)(0x10 + (i / cas.Count)); // the serial number
            return PemEncoding.WriteString("CERTIFICATE", der);
        }).ToList();
        var watch = Stopwatch.StartNew();
        var info = IcpCertificate.Inspect(set.GetProperty("leaf").GetString()!, new IcpCertificateOptions
        {
            IntermediatesPem = copies,
            Now = doc.RootElement.GetProperty("now").GetString(),
        });
        Assert.True(watch.Elapsed < TimeSpan.FromSeconds(2));
        Assert.False(info.ChainValid);
        Assert.True(info.FailureReason is "invalid_chain" or "unknown_root", info.FailureReason);
    }

    [Fact]
    public void SizeOfAllIntermediatesIsLimitedBeforeTheCertificateIsRead()
    {
        var pems = Enumerable.Repeat(new string('x', 65_536), 8).ToList();
        var ex = Assert.Throws<BrasilInterfaceCryptoException>(
            () => IcpCertificate.Inspect("not-a-pem", new IcpCertificateOptions { IntermediatesPem = pems }));
        Assert.Equal(CryptoErrorKind.InvalidInput, ex.Kind);
        pems.Add("x");
        ex = Assert.Throws<BrasilInterfaceCryptoException>(
            () => IcpCertificate.Inspect("not-a-pem", new IcpCertificateOptions { IntermediatesPem = pems }));
        Assert.Equal(CryptoErrorKind.InvalidArgument, ex.Kind);
        Assert.Equal("icpCertificate.R1", ex.Rule);
        Assert.Equal("intermediatesPem", ex.Field);
    }

    [Fact]
    public void RefusesANullTextAndAnEmptyNow()
    {
        foreach (var (options, rule, field) in new[]
        {
            (new IcpCertificateOptions { IntermediatesPem = [null!] }, "C-OPT-2", "intermediatesPem"),
            (new IcpCertificateOptions { RootsPem = [null!] }, "C-OPT-2", "rootsPem"),
            (new IcpCertificateOptions { Now = "" }, "C-SIG-10", "now"),
        })
        {
            var ex = Assert.Throws<BrasilInterfaceCryptoException>(() => IcpCertificate.Inspect("not-a-pem", options));
            Assert.Equal((CryptoErrorKind.InvalidArgument, rule, field), (ex.Kind, ex.Rule, ex.Field));
        }
    }

    [Fact]
    public void RootOverThePemLimitIsHandledAsAMalformedOne()
    {
        var (caPem, leafPem) = MakeChain(
            new DateTimeOffset(2025, 1, 1, 0, 0, 0, TimeSpan.Zero),
            new DateTimeOffset(2028, 1, 1, 0, 0, 0, TimeSpan.Zero),
            X509KeyUsageFlags.DigitalSignature, null, null, null);
        foreach (var root in new[] { "not-a-pem", caPem.PadRight(65_537, 'x') })
        {
            var info = IcpCertificate.Inspect(leafPem, new IcpCertificateOptions { RootsPem = new[] { caPem, root }, Now = "2026-06-01" });
            Assert.Equal("invalid_chain", info.FailureReason);
        }
    }

    [Fact]
    public void InspectBadCases()
    {
        var (caPem, leafPem) = MakeChain(
            new DateTimeOffset(2025, 1, 1, 0, 0, 0, TimeSpan.Zero),
            new DateTimeOffset(2026, 1, 1, 0, 0, 0, TimeSpan.Zero),
            X509KeyUsageFlags.DigitalSignature,
            null,
            "2.16.76.1.3.3",
            "12345678000195");

        var expired = IcpCertificate.Inspect(leafPem, new IcpCertificateOptions { RootsPem = new[] { caPem }, Now = "2026-06-01" });
        Assert.False(expired.ChainValid);
        Assert.Equal("invalid", expired.Status);
        Assert.Equal("expired", expired.FailureReason);

        var unknown = IcpCertificate.Inspect(leafPem, new IcpCertificateOptions { Now = "2025-06-01" });
        Assert.False(unknown.ChainValid);
        Assert.Equal("unknown_root", unknown.FailureReason);

        var wrongPurpose = IcpCertificate.Inspect(leafPem, new IcpCertificateOptions
        {
            RootsPem = new[] { caPem },
            Now = "2025-06-01",
            Purpose = CertificatePurpose.ClientAuth,
        });
        Assert.False(wrongPurpose.ChainValid);
        Assert.Equal("wrong_purpose", wrongPurpose.FailureReason);

        Assert.Throws<BrasilInterfaceCryptoException>(() => IcpCertificate.Inspect("not-a-pem"));
    }

    [Fact]
    public void NeverReadsPemInsideACertificate()
    {
        // .NET looks for PEM text in what it cannot read as DER, and the check before it does not see that certificate.
        var hidden = CmsFileBuilder.Encode(w =>
        {
            using (w.PushSequence())
            {
                using (w.PushSequence()) w.WriteNull();
                w.WriteOctetString(System.Text.Encoding.ASCII.GetBytes("\n" + SharedCasesTests.Certificate("crl_full_urls")));
            }
        });
        var pem = PemEncoding.WriteString("CERTIFICATE", hidden);
        var err = Assert.Throws<BrasilInterfaceCryptoException>(() => IcpCertificate.Inspect(pem));
        Assert.Equal(CryptoErrorKind.InvalidInput, err.Kind);
    }
}
