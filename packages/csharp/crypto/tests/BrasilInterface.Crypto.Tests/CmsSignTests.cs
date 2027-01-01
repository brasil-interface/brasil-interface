using System.Diagnostics;
using System.Text;
using BrasilInterface.Crypto;
using Xunit;

namespace BrasilInterface.Crypto.Tests;

public sealed class CmsSignTests
{
    private static (byte[] Pfx, byte[] CertPem) MakeTestPfx(int bits, string password, string otherPem = "")
    {
        var dir = Path.Combine(Path.GetTempPath(), $"cs-cms-{Guid.NewGuid():N}");
        Directory.CreateDirectory(dir);
        try
        {
            var key = Path.Combine(dir, "k.pem");
            var crt = Path.Combine(dir, "c.pem");
            var pfx = Path.Combine(dir, "a1.p12");
            Run("openssl", $"req -x509 -newkey rsa:{bits} -nodes -keyout \"{key}\" -out \"{crt}\" -subj \"/CN=TEST-ONLY A1 Signer\" -days 365 -set_serial 0x1234 -addext keyUsage=critical,digitalSignature,nonRepudiation");
            File.AppendAllText(crt, otherPem);
            Run("openssl", $"pkcs12 -export -inkey \"{key}\" -in \"{crt}\" -out \"{pfx}\" -passout pass:{password}");
            return (File.ReadAllBytes(pfx), File.ReadAllBytes(crt));
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    private static int RunCode(string file, string args)
    {
        using var p = Process.Start(new ProcessStartInfo(file, args)
        {
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
        })!;
        p.WaitForExit();
        return p.ExitCode;
    }

    private static void Run(string file, string args)
    {
        var code = RunCode(file, args);
        if (code != 0) throw new InvalidOperationException($"{file} failed: {code}");
    }

    [Fact]
    public void SignAndVerifyWithOpenssl()
    {
        var (pfx, certPem) = MakeTestPfx(2048, "test-only-pass");
        var content = Encoding.UTF8.GetBytes("TEST-ONLY document payload for detached CMS signing");
        var sig = CmsSign.Sign(new CmsSignInput(content, pfx, "test-only-pass"));
        Assert.Equal("cms_detached_der", sig.Format);
        Assert.Equal("SHA-256", sig.HashAlgorithm);
        Assert.Equal("CN=TEST-ONLY A1 Signer", sig.SignerSubject);
        Assert.Equal("1234", sig.SignerSerialNumber);

        var dir = Path.Combine(Path.GetTempPath(), $"cs-cms-ver-{Guid.NewGuid():N}");
        Directory.CreateDirectory(dir);
        try
        {
            var doc = Path.Combine(dir, "doc.bin");
            var p7s = Path.Combine(dir, "sig.p7s");
            var ca = Path.Combine(dir, "ca.pem");
            var outp = Path.Combine(dir, "out.bin");
            File.WriteAllBytes(doc, content);
            File.WriteAllBytes(p7s, sig.Signature.ToArray());
            File.WriteAllBytes(ca, certPem);
            Assert.Equal(0, RunCode("openssl", $"cms -verify -binary -inform DER -in \"{p7s}\" -content \"{doc}\" -CAfile \"{ca}\" -no_check_time -out \"{outp}\""));

            File.WriteAllBytes(doc, Encoding.UTF8.GetBytes("TAMPERED"));
            Assert.NotEqual(0, RunCode("openssl", $"cms -verify -binary -inform DER -in \"{p7s}\" -content \"{doc}\" -CAfile \"{ca}\" -no_check_time -out \"{outp}\""));
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void RejectsBadInputsWithoutLeakingPassword()
    {
        var (pfx, _) = MakeTestPfx(2048, "test-only-pass");
        const string secret = "super-secret-wrong-pass-999";
        var err = Assert.Throws<BrasilInterfaceCryptoException>(() =>
            CmsSign.Sign(new CmsSignInput(new byte[] { 1, 2 }, pfx, secret)));
        Assert.Equal(CryptoErrorKind.InvalidInput, err.Kind);
        Assert.Equal("cmsSign.R2", err.Rule);
        Assert.DoesNotContain(secret, err.Message, StringComparison.Ordinal);

        var errHash = Assert.Throws<BrasilInterfaceCryptoException>(() =>
            CmsSign.Sign(new CmsSignInput(new byte[] { 1, 2 }, pfx, "test-only-pass", "SHA-1")));
        Assert.Equal(CryptoErrorKind.InvalidArgument, errHash.Kind);
        Assert.Equal("cmsSign.R4", errHash.Rule);

        var (weak, _) = MakeTestPfx(1024, "test-only-pass");
        var errWeak = Assert.Throws<BrasilInterfaceCryptoException>(() =>
            CmsSign.Sign(new CmsSignInput(new byte[] { 1, 2 }, weak, "test-only-pass")));
        Assert.Equal(CryptoErrorKind.InvalidInput, errWeak.Kind);
        Assert.Equal("cmsSign.R3", errWeak.Rule);
    }

    /// <summary>Too many iterations and a wrong password are both seen before a part is decrypted. To make the file takes that work once.</summary>
    [Theory]
    [InlineData(20_000_000, "pw")]
    [InlineData(600_000, "wrong")]
    public void RefusesAFileBeforeItDecryptsAPart(int iterations, string password)
    {
        var dir = Directory.CreateTempSubdirectory("cs-cms-").FullName;
        try
        {
            var pfx = Path.Combine(dir, "a1.p12");
            var crt = Path.Combine(dir, "c.pem");
            File.WriteAllText(crt, CmsFileBuilder.Person.ExportCertificatePem());
            var watch = Stopwatch.StartNew();
            Run("openssl", $"pkcs12 -export -nokeys -in \"{crt}\" -out \"{pfx}\" -passout pass:pw -iter {iterations} -nomaciter");
            var work = watch.Elapsed;
            var input = new CmsSignInput(new byte[] { 1, 2 }, File.ReadAllBytes(pfx), password);
            var err = Assert.Throws<BrasilInterfaceCryptoException>(() => CmsSign.Sign(input)); // also loads the code
            watch.Restart();
            Assert.Throws<BrasilInterfaceCryptoException>(() => CmsSign.Sign(input));
            Assert.True(watch.Elapsed < work / 4, $"{watch.Elapsed} of {work}");
            Assert.Equal(CryptoErrorKind.InvalidInput, err.Kind);
            Assert.Equal("cmsSign.R2", err.Rule);
        }
        finally
        {
            Directory.Delete(dir, true);
        }
    }

    /// <summary>A certificate next to the one of the signer. The key is made here, so that none is saved.</summary>
    [Theory]
    [InlineData("crl_full_urls", true)]
    [InlineData("crl_relative_name", false)]
    public void RefusesAFileWithARelativeCrlName(string name, bool accepted)
    {
        var (pfx, _) = MakeTestPfx(2048, "test-only-pass", SharedCasesTests.Certificate(name));
        var input = new CmsSignInput(new byte[] { 1, 2 }, pfx, "test-only-pass");
        if (accepted)
        {
            Assert.False(CmsSign.Sign(input).Signature.IsEmpty);
            return;
        }
        var err = Assert.Throws<BrasilInterfaceCryptoException>(() => CmsSign.Sign(input));
        Assert.Equal(CryptoErrorKind.InvalidInput, err.Kind);
        Assert.Equal("cmsSign.R2", err.Rule);
    }
}
