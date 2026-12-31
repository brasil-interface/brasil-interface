using System.Reflection;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text.Json;
using Xunit;

namespace BrasilInterface.Crypto.Tests;

/// <summary>A malformed certificate gives InvalidInput or a result, never another exception (icpCertificate.R1).</summary>
public sealed class MalformedCertificateTests
{
    private static JsonElement Read(string file)
    {
        var path = Path.Combine(AppContext.BaseDirectory, "../../../../../../../../spec", file);
        using var doc = JsonDocument.Parse(File.ReadAllText(path));
        return doc.RootElement.Clone();
    }

    private static IcpCertificateInfo? InspectOrInvalidInput(string leaf, string ca, string root, string now)
    {
        try
        {
            return IcpCertificate.Inspect(leaf, new IcpCertificateOptions
            {
                IntermediatesPem = [ca],
                RootsPem = [root],
                Now = now,
            });
        }
        catch (BrasilInterfaceCryptoException ex)
        {
            Assert.Equal(CryptoErrorKind.InvalidInput, ex.Kind);
            return null;
        }
    }

    [Theory]
    [InlineData("malformed")]
    [InlineData("refused")]
    [InlineData("noHolder")]
    public void MalformedCertificates(string list)
    {
        var doc = Read("domains/icpCertificate/malformed.json");
        foreach (var entry in doc.GetProperty(list).EnumerateObject())
        {
            var info = InspectOrInvalidInput(
                entry.Value.GetString()!, doc.GetProperty("ca").GetString()!,
                doc.GetProperty("root").GetString()!, doc.GetProperty("now").GetString()!);
            Assert.False(list == "refused" && info is { ChainValid: true }, entry.Name);
            Assert.False(list == "noHolder" && info?.Cpf is not null, entry.Name);
        }
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public void RandomChangesGiveInvalidInputOrAResult(bool changeTheCa)
    {
        var good = Read("cases/icpCertificate.json").GetProperty("cases").EnumerateArray()
            .Single(c => c.GetProperty("id").GetString() == "icpCertificate.inspect.policies_without_constraint");
        var leaf = good.GetProperty("args")[0].GetString()!;
        var options = good.GetProperty("options");
        var ca = options.GetProperty("intermediatesPem")[0].GetString()!;
        var root = options.GetProperty("rootsPem")[0].GetString()!;
        var now = options.GetProperty("now").GetString()!;
        Assert.True(InspectOrInvalidInput(leaf, ca, root, now) is { ChainValid: true });

        using var cert = X509Certificate2.CreateFromPem(changeTheCa ? ca : leaf);
        for (int i = 0; i < 3000; i++)
        {
            var random = SHA256.HashData(BitConverter.GetBytes(i)); // the same changes in every run, on every system
            var der = cert.RawData;
            for (int n = random[0] % 3; n >= 0; n--)
            {
                der[((random[(3 * n) + 1] << 8) | random[(3 * n) + 2]) % der.Length] = random[(3 * n) + 3];
            }
            var pem = PemEncoding.WriteString("CERTIFICATE", der);
            var info = changeTheCa
                ? InspectOrInvalidInput(leaf, pem, root, now)
                : InspectOrInvalidInput(pem, ca, root, now);
            Assert.False(info is { ChainValid: true } && !der.AsSpan().SequenceEqual(cert.RawData), pem);
        }
    }

    [Fact]
    public void RootsOfThePackagePass()
    {
        var field = typeof(IcpCertificate).Assembly.GetType("BrasilInterface.Crypto.IcpRoots", throwOnError: true)!
            .GetField("DefaultPem", BindingFlags.Static | BindingFlags.NonPublic)!;
        var roots = (string[])field.GetValue(null)!;
        Assert.Equal(2, roots.Length);
        foreach (var root in roots)
        {
            Assert.True(IcpCertificate.Inspect(root, new IcpCertificateOptions { Now = "2026-06-01" }).ChainValid);
        }
    }
}
