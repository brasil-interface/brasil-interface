using System.Text.Json;
using Xunit;

namespace BrasilInterface.Crypto.Tests;

public sealed class SharedCasesTests
{
    private static readonly string CasesPath = Path.GetFullPath(
        Path.Combine(AppContext.BaseDirectory, "../../../../../../../../spec/cases/icpCertificate.json"));

    public static IEnumerable<object[]> Cases()
    {
        using var doc = JsonDocument.Parse(File.ReadAllText(CasesPath));
        foreach (var tc in doc.RootElement.GetProperty("cases").EnumerateArray())
        {
            yield return new object[] { tc.GetProperty("id").GetString()!, tc.GetRawText() };
        }
    }

    /// <summary>The certificate that a case inspects.</summary>
    internal static string Certificate(string name)
    {
        using var doc = JsonDocument.Parse(File.ReadAllText(CasesPath));
        return doc.RootElement.GetProperty("cases").EnumerateArray()
            .First(c => c.GetProperty("id").GetString() == "icpCertificate.inspect." + name)
            .GetProperty("args")[0].GetString()!;
    }

    [Theory]
    [MemberData(nameof(Cases))]
    public void SharedCase(string id, string rawJson)
    {
        _ = id;
        using var doc = JsonDocument.Parse(rawJson);
        var tc = doc.RootElement;
        var pem = tc.GetProperty("args")[0].GetString()!;
        var optsEl = tc.TryGetProperty("options", out var o) ? o : default;
        var intermediates = optsEl.ValueKind == JsonValueKind.Object && optsEl.TryGetProperty("intermediatesPem", out var im)
            ? im.EnumerateArray().Select(x => x.GetString()!).ToList()
            : null;
        var roots = optsEl.ValueKind == JsonValueKind.Object && optsEl.TryGetProperty("rootsPem", out var rt)
            ? rt.EnumerateArray().Select(x => x.GetString()!).ToList()
            : null;
        var now = optsEl.ValueKind == JsonValueKind.Object && optsEl.TryGetProperty("now", out var nw)
            ? nw.GetString()
            : null;
        var purposeStr = optsEl.ValueKind == JsonValueKind.Object && optsEl.TryGetProperty("purpose", out var pu)
            ? pu.GetString()
            : "any";
        var purpose = purposeStr switch
        {
            "signing" => CertificatePurpose.Signing,
            "clientAuth" => CertificatePurpose.ClientAuth,
            _ => CertificatePurpose.Any,
        };
        var opts = new IcpCertificateOptions
        {
            IntermediatesPem = intermediates,
            RootsPem = roots,
            Now = now,
            Purpose = purpose,
        };

        var exp = tc.GetProperty("expect");
        if (exp.TryGetProperty("error", out var errEl))
        {
            var ex = Assert.Throws<BrasilInterfaceCryptoException>(() => IcpCertificate.Inspect(pem, opts));
            var expectedKind = errEl.GetProperty("kind").GetString() == "invalid_argument"
                ? CryptoErrorKind.InvalidArgument
                : CryptoErrorKind.InvalidInput;
            Assert.Equal(expectedKind, ex.Kind);
            Assert.Equal(errEl.GetProperty("rule").GetString(), ex.Rule);
            if (errEl.TryGetProperty("field", out var fieldEl))
            {
                Assert.Equal(fieldEl.GetString(), ex.Field);
            }
            return;
        }

        var info = IcpCertificate.Inspect(pem, opts);
        var want = exp.GetProperty("returns");
        Assert.Equal(want.GetProperty("kind").GetString(), info.Kind);
        Assert.Equal(want.GetProperty("cpf").GetString(), info.Cpf);
        Assert.Equal(want.GetProperty("cnpj").GetString(), info.Cnpj);
        Assert.Equal(want.GetProperty("chainValid").GetBoolean(), info.ChainValid);
        Assert.Equal(want.GetProperty("revocation").GetString(), info.Revocation);
        Assert.Equal(want.GetProperty("status").GetString(), info.Status);
        if (want.TryGetProperty("purposes", out var purposes))
        {
            Assert.Equal(purposes.EnumerateArray().Select(x => x.GetString()), info.Purposes);
        }
        var reason = want.GetProperty("failureReason");
        // A list holds the reasons the rule allows (icpCertificate.R3).
        var reasons = reason.ValueKind == JsonValueKind.Array ? reason.EnumerateArray().ToList() : [reason];
        Assert.Contains(info.FailureReason, reasons.Select(x => x.GetString()));
    }
}
