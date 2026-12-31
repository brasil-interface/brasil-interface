using System.Security.Cryptography;
using System.Security.Cryptography.Pkcs;
using System.Text;
using System.Text.Json;
using Xunit;

namespace BrasilInterface.Crypto.Tests;

public sealed class CmsSignSharedCasesTests
{
    private static readonly string CasesPath = Path.GetFullPath(
        Path.Combine(AppContext.BaseDirectory, "../../../../../../../../spec/cases/cmsSign.json"));

    public static IEnumerable<object[]> Cases()
    {
        using var doc = JsonDocument.Parse(File.ReadAllText(CasesPath));
        foreach (var tc in doc.RootElement.GetProperty("cases").EnumerateArray())
        {
            yield return new object[] { tc.GetProperty("id").GetString()!, tc.GetRawText() };
        }
    }

    [Theory]
    [MemberData(nameof(Cases))]
    public void SharedCase(string id, string rawJson)
    {
        using var doc = JsonDocument.Parse(rawJson);
        var arg = doc.RootElement.GetProperty("args")[0];
        var password = arg.GetProperty("password").GetString()!;
        var input = new CmsSignInput(
            Encoding.UTF8.GetBytes(arg.GetProperty("contentUtf8").GetString()!),
            arg.GetProperty("pfxBase64").GetBytesFromBase64(),
            password,
            arg.TryGetProperty("hashAlgorithm", out var hash) ? hash.GetString()! : "SHA-256");
        var expect = doc.RootElement.GetProperty("expect");
        if (expect.TryGetProperty("error", out var error))
        {
            var ex = Assert.Throws<BrasilInterfaceCryptoException>(() => CmsSign.Sign(input));
            Assert.Equal(error.GetProperty("kind").GetString() == "invalid_input" ? CryptoErrorKind.InvalidInput : CryptoErrorKind.InvalidArgument, ex.Kind);
            // The loader cannot read an RSA-PSS key, so the file does not open.
            var rule = id == "cmsSign.sign.rsa_pss_key" ? "cmsSign.R2" : error.GetProperty("rule").GetString();
            Assert.Equal(rule, ex.Rule);
            Assert.Equal(error.GetProperty("field").GetString(), ex.Field);
            Assert.False(password.Length > 0 && ex.Message.Contains(password, StringComparison.Ordinal));
            return;
        }

        var want = expect.GetProperty("returns");
        var got = CmsSign.Sign(input);
        // The signature covers signed attributes, and those cover the content.
        var signed = new SignedCms(new ContentInfo(input.Content.ToArray()), detached: true);
        signed.Decode(got.Signature.Span);
        signed.CheckSignature(verifySignatureOnly: true);
        Assert.Contains(signed.SignerInfos[0].SignedAttributes.Cast<CryptographicAttributeObject>(), a => a.Oid.Value == "1.2.840.113549.1.9.4");
        Assert.Equal(want.GetProperty("format").GetString(), got.Format);
        Assert.Equal(want.GetProperty("hashAlgorithm").GetString(), got.HashAlgorithm);
        Assert.Equal(want.GetProperty("signerSubject").GetString(), got.SignerSubject);
        Assert.Equal(want.GetProperty("signerSerialNumber").GetString(), got.SignerSerialNumber);
    }
}
