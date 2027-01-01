using System.Text.Json;
using System.Text.Json.Nodes;
using Xunit;

namespace BrasilInterface.Crypto.Tests;

public sealed class CmsSignatureSharedCasesTests
{
    /// <summary>The fields of a certificate that icpCertificate.json compares.</summary>
    private static readonly string[] CertificateFields =
        ["kind", "cpf", "cnpj", "chainValid", "revocation", "status", "failureReason"];

    /// <summary>
    /// .NET stops at an issuer with the right name whose signature or CA mark is wrong, and calls it invalid_chain, where
    /// Java finds no route and says unknown_root. For the name of a root icpCertificate.R3 takes both.
    /// </summary>
    private static readonly HashSet<string> ChainReasonsOfDotnet = new(
        new[]
        {
            "false_root_with_the_name_of_the_real_one",
            "forged_issuer_and_serial_named_by_key_id", "forged_issuer_and_serial_named_by_key_id_other_order",
            "forged_key_id_named_by_serial", "forged_key_id_named_by_serial_other_order",
            "copy_of_the_root_name_next_to_the_root", "copy_of_the_root_name_next_to_the_root_other_order",
            "issued_by_a_person", "issued_by_a_person_other_order",
            "issued_by_one_without_the_ca_mark", "issued_by_one_without_the_ca_mark_other_order",
        }.Select(name => "cmsSignature.inspect." + name),
        StringComparer.Ordinal);

    /// <summary>macOS does not load a certificate with a value inside that is not DER, so R1 lets it refuse the file.</summary>
    private static readonly HashSet<string> RefusedOnMacOs = new(
        [
            "cmsSignature.inspect.copy_that_differs_in_one_byte",
            "cmsSignature.inspect.copy_that_differs_in_one_byte_other_order",
        ],
        StringComparer.Ordinal);

    private static readonly JsonSerializerOptions CamelCase = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase };

    private static readonly Dictionary<string, JsonElement> ById = Read();

    private static Dictionary<string, JsonElement> Read()
    {
        var path = Path.Combine(AppContext.BaseDirectory, "../../../../../../../../spec/cases/cmsSignature.json");
        using var doc = JsonDocument.Parse(File.ReadAllText(path));
        return doc.RootElement.GetProperty("cases").EnumerateArray()
            .ToDictionary(c => c.GetProperty("id").GetString()!, c => c.Clone());
    }

    internal static JsonElement Case(string name) => ById["cmsSignature.inspect." + name];

    internal static byte[] Content(JsonElement tc) => tc.GetProperty("args")[0].GetProperty("contentBase64").GetBytesFromBase64();

    internal static byte[] Signature(JsonElement tc) =>
        tc.GetProperty("args")[0].GetProperty("signatureBase64").GetBytesFromBase64();

    internal static CmsSignatureOptions Options(JsonElement tc)
    {
        var options = tc.GetProperty("options");
        return new CmsSignatureOptions
        {
            IntermediatesPem = List(options, "intermediatesPem"),
            RootsPem = List(options, "rootsPem"),
            Now = options.GetProperty("now").GetString(),
        };
    }

    private static string[]? List(JsonElement options, string name) =>
        options.TryGetProperty(name, out var list) ? list.EnumerateArray().Select(e => e.GetString()!).ToArray() : null;

    public static TheoryData<string> Ids() => new(ById.Keys);

    [Theory]
    [MemberData(nameof(Ids))]
    public void SharedCase(string id)
    {
        var tc = ById[id];
        var expect = tc.GetProperty("expect");
        if (expect.TryGetProperty("error", out var error))
        {
            var ex = Assert.Throws<BrasilInterfaceCryptoException>(
                () => CmsSignature.Inspect(Content(tc), Signature(tc), Options(tc)));
            Assert.Equal(error.GetProperty("kind").GetString() == "invalid_input" ? CryptoErrorKind.InvalidInput : CryptoErrorKind.InvalidArgument, ex.Kind);
            Assert.Equal(error.GetProperty("rule").GetString(), ex.Rule);
            Assert.Equal(error.GetProperty("field").GetString(), ex.Field);
            Assert.Equal("cmsSignature.inspect", ex.Function);
            return;
        }
        if (OperatingSystem.IsMacOS()
            && RefusedOnMacOs.Contains(id)
            && Record.Exception(() => CmsSignature.Inspect(Content(tc), Signature(tc), Options(tc))) is { } refused)
        {
            var ex = Assert.IsType<BrasilInterfaceCryptoException>(refused);
            Assert.Equal(CryptoErrorKind.InvalidInput, ex.Kind);
            Assert.Equal("cmsSignature.R1", ex.Rule);
            Assert.Equal("signature", ex.Field);
            return;
        }
        // The whole result, so that a name or a CPF that comes out of a signer that failed is seen.
        var got = JsonSerializer.SerializeToNode(CmsSignature.Inspect(Content(tc), Signature(tc), Options(tc)), CamelCase)!;
        foreach (var signer in got["signers"]!.AsArray())
        {
            if (signer!["certificate"] is JsonObject certificate)
            {
                foreach (var field in certificate.Select(f => f.Key).Except(CertificateFields).ToArray()) certificate.Remove(field);
            }
        }
        var reason = got["signers"]![0]!["certificateFailure"];
        if (ChainReasonsOfDotnet.Contains(id) && reason?.GetValue<string>() == "invalid_chain") reason.ReplaceWith("unknown_root");
        var want = JsonNode.Parse(expect.GetProperty("returns").GetRawText());
        Assert.True(JsonNode.DeepEquals(want, got), $"want {want?.ToJsonString()}\ngot {got.ToJsonString()}");
    }
}
