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

    private static IcpCertificateInfo? InspectOrInvalidInput(
        string leaf, string ca, string root, string now, CertificatePurpose purpose = CertificatePurpose.Any)
    {
        try
        {
            return IcpCertificate.Inspect(leaf, new IcpCertificateOptions
            {
                IntermediatesPem = [ca],
                RootsPem = [root],
                Now = now,
                Purpose = purpose,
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
    public void AnExtensionThatCannotBeReadDoesNotPassSigning()
    {
        var doc = Read("domains/icpCertificate/signing.json");
        foreach (var entry in doc.GetProperty("refused").EnumerateObject())
        {
            var info = InspectOrInvalidInput(
                entry.Value.GetString()!, doc.GetProperty("ca").GetString()!, doc.GetProperty("root").GetString()!,
                doc.GetProperty("now").GetString()!, CertificatePurpose.Signing);
            Assert.False(info is { ChainValid: true }, entry.Name);
        }
    }

    [Fact]
    public void DeepNestingGivesInvalidInputOrAResultOnASmallStack()
    {
        var doc = Read("domains/icpCertificate/nested.json");
        string Text(string key) => doc.GetProperty(key).GetString()!;
        Exception? failure = null;
        var thread = new Thread(
            () =>
            {
                failure = Record.Exception(() =>
                {
                    foreach (var entry in doc.GetProperty("certificates").EnumerateObject())
                    {
                        InspectOrInvalidInput(entry.Value.GetString()!, Text("ca"), Text("root"), Text("now"));
                    }
                    foreach (var entry in doc.GetProperty("intermediates").EnumerateObject())
                    {
                        InspectOrInvalidInput(Text("leaf"), entry.Value.GetString()!, Text("root"), Text("now"));
                    }
                });
            },
            256 * 1024);
        thread.Start();
        thread.Join();
        Assert.Null(failure);
    }

    /// <summary>.NET also takes CAs from the stores of the system, where the filter of the intermediates is not used.</summary>
    [Fact]
    public void ACaFromTheSystemStoreIsHeldToTheAlgorithmList()
    {
        if (OperatingSystem.IsMacOS()) return; // no CA can be added to its store from here
        if (Environment.GetEnvironmentVariable("CI") is null) return; // it writes to the user's own store
        var weak = Read("cases/icpCertificate.json").GetProperty("cases").EnumerateArray()
            .Single(c => c.GetProperty("id").GetString() == "icpCertificate.inspect.ca_key_rsa_1024");
        var options = weak.GetProperty("options");
        using var ca = X509Certificate2.CreateFromPem(options.GetProperty("intermediatesPem")[0].GetString()!);
        using var store = new X509Store(StoreName.CertificateAuthority, StoreLocation.CurrentUser);
        store.Open(OpenFlags.ReadWrite);
        store.Add(ca);
        try
        {
            var info = IcpCertificate.Inspect(weak.GetProperty("args")[0].GetString()!, new IcpCertificateOptions
            {
                RootsPem = [options.GetProperty("rootsPem")[0].GetString()!],
                Now = options.GetProperty("now").GetString(),
            });
            Assert.False(info.ChainValid);
            Assert.Equal("weak_algorithm", info.FailureReason);
        }
        finally
        {
            store.Remove(ca);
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
