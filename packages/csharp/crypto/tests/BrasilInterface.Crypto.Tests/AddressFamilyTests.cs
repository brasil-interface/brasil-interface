using System.Diagnostics;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using Xunit;
using static BrasilInterface.Crypto.Tests.CmsFileBuilder;

namespace BrasilInterface.Crypto.Tests;

/// <summary>IP address blocks with an address family twice (icpCertificate.R1). The keys stay in memory.</summary>
public sealed class AddressFamilyTests
{
    /// <summary>Not the key of the signer: a .pfx has one certificate for its key.</summary>
    private static readonly RSA OtherKey = RSA.Create(2048);
    private const string OneOfEach = "0001 000101 0002 000201";

    /// <summary>One block for each family (AFI and SAFI), all with the same prefix.</summary>
    private static X509Extension Blocks(string families) => new("1.3.6.1.5.5.7.1.7", Encode(w =>
    {
        using (w.PushSequence())
        {
            foreach (var family in families.Split(' '))
            {
                using (w.PushSequence())
                {
                    w.WriteOctetString(Convert.FromHexString(family));
                    using (w.PushSequence()) w.WriteBitString([10]);
                }
            }
        }
    }), false);

    private static X509Certificate2 Make(string name, X509Certificate2? issuer, X509Extension blocks)
    {
        var request = new CertificateRequest("CN=" + name, OtherKey, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        request.CertificateExtensions.Add(new X509BasicConstraintsExtension(issuer is null, false, 0, true));
        request.CertificateExtensions.Add(blocks);
        if (issuer is null) return request.CreateSelfSigned(DateTimeOffset.UtcNow.AddDays(-9), DateTimeOffset.UtcNow.AddDays(9));
        return request.Create(issuer, issuer.NotBefore, issuer.NotAfter, [1]);
    }

    private static void AssertInvalid(string rule, Action call)
    {
        var ex = Assert.Throws<BrasilInterfaceCryptoException>(call);
        Assert.Equal(CryptoErrorKind.InvalidInput, ex.Kind);
        Assert.Equal(rule, ex.Rule);
    }

    [Fact]
    public void OneBlockForEachFamilyPasses()
    {
        using var root = Make("TEST-ONLY BLOCKS", null, Blocks(OneOfEach));
        using var person = Make("TEST-ONLY PERSON", root, Blocks(OneOfEach));
        var info = IcpCertificate.Inspect(
            person.ExportCertificatePem(), new IcpCertificateOptions { RootsPem = [root.ExportCertificatePem()] });
        Assert.Null(info.FailureReason);
        Assert.True(info.ChainValid);
        var file = new CmsFileBuilder { Certificates = [Person.RawData, person.RawData] };
        Assert.Equal("signatures_ok_revocation_unchecked", file.Inspect().Status);
        Assert.False(Sign(person).IsEmpty);
    }

    [Theory]
    [InlineData("0001 0001")]
    [InlineData("0001 0002 0001")]
    [InlineData("000101 0002 000101")]
    public void AFamilyTwiceIsRefused(string families) => AssertRefused(Blocks(families));

    [Theory]
    [InlineData("0500")]
    [InlineData("30020500")]
    [InlineData("30000500")] // one more value after the list
    [InlineData("308030060402000105000000")] // not DER
    public void BlocksThatCannotBeReadAreRefused(string value) =>
        AssertRefused(new X509Extension("1.3.6.1.5.5.7.1.7", Convert.FromHexString(value), false));

    private static void AssertRefused(X509Extension blocks)
    {
        using var ca = Make("TEST-ONLY BLOCKS", null, blocks);
        var pem = ca.ExportCertificatePem();
        AssertInvalid("icpCertificate.R1", () => IcpCertificate.Inspect(pem));
        // As a root it cannot be read, and as an intermediate it is ignored.
        var person = Person.ExportCertificatePem();
        var root = Root.ExportCertificatePem();
        var info = IcpCertificate.Inspect(person, new IcpCertificateOptions { RootsPem = [root, pem] });
        Assert.Equal("invalid_chain", info.FailureReason);
        info = IcpCertificate.Inspect(person, new IcpCertificateOptions { RootsPem = [root], IntermediatesPem = [pem] });
        Assert.True(info.ChainValid);
        AssertInvalid("cmsSignature.R1", () => new CmsFileBuilder { Certificates = [Person.RawData, ca.RawData] }.Inspect());
        AssertInvalid("cmsSign.R2", () => Sign(ca));
    }

    /// <summary>With a .pfx that also has the other certificate.</summary>
    private static ReadOnlyMemory<byte> Sign(X509Certificate2 other)
    {
        using var withKey = Person.CopyWithPrivateKey(Key);
        using var plain = X509CertificateLoader.LoadCertificate(other.RawData);
        var pfx = new X509Certificate2Collection { withKey, plain }.Export(X509ContentType.Pkcs12, "test-only-pass")!;
        return CmsSign.Sign(new CmsSignInput(Document, pfx, "test-only-pass")).Signature;
    }

    [Fact]
    public void ManyFamiliesTwiceAndManySignersEndFast()
    {
        using var ca = Make("TEST-ONLY BLOCKS", null, Blocks(string.Join(' ', Enumerable.Repeat(OneOfEach, 1000))));
        var file = new CmsFileBuilder { Signers = 16, Certificates = [Person.RawData, ca.RawData] };
        var watch = Stopwatch.StartNew();
        AssertInvalid("cmsSignature.R1", () => file.Inspect());
        Assert.True(watch.Elapsed < TimeSpan.FromSeconds(5), watch.Elapsed.ToString());
    }
}
