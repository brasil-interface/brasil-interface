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
        _ = id;
        using var doc = JsonDocument.Parse(rawJson);
        var arg = doc.RootElement.GetProperty("args")[0];
        var password = arg.GetProperty("password").GetString()!;
        var input = new CmsSignInput(
            Encoding.UTF8.GetBytes(arg.GetProperty("contentUtf8").GetString()!),
            arg.GetProperty("pfxBase64").GetBytesFromBase64(),
            password);
        var expect = doc.RootElement.GetProperty("expect");
        if (expect.TryGetProperty("error", out var error))
        {
            var ex = Assert.Throws<BrasilInterfaceCryptoException>(() => CmsSign.Sign(input));
            Assert.Equal("invalid_input", error.GetProperty("kind").GetString());
            Assert.Equal(CryptoErrorKind.InvalidInput, ex.Kind);
            Assert.Equal(error.GetProperty("rule").GetString(), ex.Rule);
            Assert.Equal(error.GetProperty("field").GetString(), ex.Field);
            Assert.DoesNotContain(password, ex.Message, StringComparison.Ordinal);
            return;
        }

        var want = expect.GetProperty("returns");
        var got = CmsSign.Sign(input);
        Assert.Equal(want.GetProperty("format").GetString(), got.Format);
        Assert.Equal(want.GetProperty("hashAlgorithm").GetString(), got.HashAlgorithm);
        Assert.Equal(want.GetProperty("signerSubject").GetString(), got.SignerSubject);
        Assert.Equal(want.GetProperty("signerSerialNumber").GetString(), got.SignerSerialNumber);
    }
}
