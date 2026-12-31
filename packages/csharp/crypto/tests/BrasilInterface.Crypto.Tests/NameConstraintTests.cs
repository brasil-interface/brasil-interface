using System.Diagnostics;
using System.Formats.Asn1;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using Xunit;
using static BrasilInterface.Crypto.Tests.CmsFileBuilder;

namespace BrasilInterface.Crypto.Tests;

/// <summary>The limit of icpCertificate.R3 and cmsSignature.R7 for the work of name constraints. The keys stay in memory.</summary>
public sealed class NameConstraintTests
{
    private const int DnsName = 2;
    private const int Address = 6;

    private static byte[] Names(int tag, IEnumerable<string> names) => Encode(w =>
    {
        using (w.PushSequence())
        {
            foreach (var name in names) w.WriteCharacterString(UniversalTagNumber.IA5String, name, new(TagClass.ContextSpecific, tag));
        }
    });

    private static byte[] Constraints(bool permitted, int tag, IEnumerable<string> names) => Encode(w =>
    {
        using (w.PushSequence())
        using (w.PushSequence(new Asn1Tag(TagClass.ContextSpecific, permitted ? 0 : 1)))
        {
            foreach (var name in names) w.WriteEncodedValue(Names(tag, [name]));
        }
    });

    private static X509Certificate2 Ca(string name, X509Certificate2? issuer, byte[]? san, byte[] constraints)
    {
        var request = new CertificateRequest("CN=" + name, Key, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        request.CertificateExtensions.Add(new X509BasicConstraintsExtension(true, false, 0, true));
        if (san is not null) request.CertificateExtensions.Add(new X509Extension("2.5.29.17", san, false));
        request.CertificateExtensions.Add(new X509Extension("2.5.29.30", constraints, true));
        var (from, to) = (DateTimeOffset.UtcNow.AddDays(-9), DateTimeOffset.UtcNow.AddDays(9));
        if (issuer is null) return request.CreateSelfSigned(from, to);
        using var made = request.Create(issuer, issuer.NotBefore, issuer.NotAfter, RandomNumberGenerator.GetBytes(8));
        return made.CopyWithPrivateKey(Key);
    }

    /// <summary>A good certificate next to a CA that asks for the most work, and for one byte more.</summary>
    [Theory]
    [InlineData(0, 300_000_000)] // icpCertificate.inspect
    [InlineData(1, 300_000_000)]
    [InlineData(5, 300_000_000)]
    [InlineData(6, 250_000_000)]
    [InlineData(16, 93_750_000)]
    public void TheWorkHasALimit(int signers, int most)
    {
        var san = Names(DnsName, [new string('a', 20_000)]);
        var names = san.Length + Person.SubjectName.RawData.Length + Root.SubjectName.RawData.Length
            + new X500DistinguishedName("CN=TEST-ONLY CA").RawData.Length;
        foreach (var over in new[] { 0, 1 })
        {
            var size = (most / names) + over;
            // One long address, which is never compared with a DNS name. The rest is four headers of four bytes.
            var constraints = Constraints(false, Address, [new string('a', size - 16)]);
            Assert.Equal(size, constraints.Length);
            using var ca = Ca("TEST-ONLY CA", null, san, constraints);
            string[] failures;
            if (signers == 0)
            {
                failures = [IcpCertificate.Inspect(Person.ExportCertificatePem(), new IcpCertificateOptions
                {
                    IntermediatesPem = [ca.ExportCertificatePem()],
                    RootsPem = [Root.ExportCertificatePem()],
                }).FailureReason ?? ""];
            }
            else
            {
                var file = new CmsFileBuilder { Signers = signers, Certificates = [Person.RawData, ca.RawData] };
                failures = [.. file.Inspect().Signers.Select(s => s.CertificateFailure ?? s.FailureReason ?? "")];
                Assert.Equal(signers, failures.Length);
            }
            Assert.All(failures, failure => Assert.Equal(over == 0 ? "" : "unknown_root", failure));
        }
    }

    [Theory]
    [InlineData("pessoa.orgao7.example", null)]
    [InlineData("pessoa.other.example", "invalid_chain")]
    public void ARealNumberOfConstraintsIsStillChecked(string name, string? failure)
    {
        var permitted = Enumerable.Range(0, 100).Select(i => $"orgao{i}.example");
        using var root = Ca("TEST-ONLY CONSTRAINED", null, null, Constraints(true, DnsName, permitted));
        var request = new CertificateRequest("CN=TEST-ONLY PERSON", Key, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        request.CertificateExtensions.Add(new X509Extension("2.5.29.17", Names(DnsName, [name]), false));
        using var person = request.Create(root, root.NotBefore, root.NotAfter, [1]);
        var info = IcpCertificate.Inspect(
            person.ExportCertificatePem(), new IcpCertificateOptions { RootsPem = [root.ExportCertificatePem()] });
        Assert.Equal(failure, info.FailureReason);
        Assert.Equal(failure is null, info.ChainValid);
    }

    [Fact]
    public void ManyNamesAndConstraintsEndFast()
    {
        var san = Names(Address, Enumerable.Repeat("a://b", 700));
        var constraints = Constraints(false, Address, Enumerable.Repeat("c", 1000));
        var cas = new List<X509Certificate2>();
        for (int i = 0; i < 30; i++) cas.Add(Ca($"TEST-ONLY {i}", cas.LastOrDefault(), san, constraints));
        var watch = Stopwatch.StartNew();
        var info = IcpCertificate.Inspect(cas[^1].ExportCertificatePem(), new IcpCertificateOptions
        {
            IntermediatesPem = [.. cas.Skip(1).SkipLast(1).Select(ca => ca.ExportCertificatePem())],
            RootsPem = [cas[0].ExportCertificatePem()],
        });
        Assert.True(watch.Elapsed < TimeSpan.FromSeconds(5), watch.Elapsed.ToString());
        Assert.Equal("unknown_root", info.FailureReason);
        cas.ForEach(ca => ca.Dispose());
    }
}
