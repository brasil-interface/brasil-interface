using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>The cases every language shares. How to read them is in "about", at the top of spec/domains/receivedInvoice/cases.json.</summary>
internal static class ReceivedInvoiceCases
{
    /// <summary>What C# can pass. The other needs are a value of a wrong type and an unknown name. A bad environment is a number that is not in the enum.</summary>
    private static readonly string[] Can = ["nullRequest", "nullField", "anyEnvironment", "refusesWeakKey", "checksVersion"];
    private static readonly JsonSerializerOptions AsSpec = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase, Converters = { new JsonStringEnumConverter(JsonNamingPolicy.CamelCase) } };

    internal static readonly JsonObject All = Load();
    internal static readonly Issued Root = Issued.Root("Invented Company Root CA");
    internal static readonly Issued Middle = Root.Authority("Invented Company CA");
    internal static readonly Issued Company = Middle.Company("EMPRESA INVENTADA:12ABC34501DE35");
    internal static readonly Issued ServerRoot = Issued.Root("Invented Server CA");
    internal static readonly Issued Server = ServerRoot.Server("127.0.0.1");
    private static readonly Dictionary<string, string> Pems = PemTexts();

    /// <summary>What no error may show: the secrets of the cases, and a line of each key and certificate.</summary>
    internal static readonly string[] Hidden =
    [
        .. All["secrets"]!.AsArray().Select(each => (string)each!),
        .. Pems.Values.Where(pem => pem.StartsWith("-----", StringComparison.Ordinal)).Select(pem => pem.Split('\n')[2]).Where(line => line.Length == 64),
    ];

    private static JsonObject Load()
    {
        string? folder = AppContext.BaseDirectory;
        while (!File.Exists(Path.Combine(folder!, "spec", "domains", "receivedInvoice", "cases.json")))
        {
            folder = Path.GetDirectoryName(folder);
        }

        return JsonNode.Parse(File.ReadAllText(Path.Combine(folder!, "spec", "domains", "receivedInvoice", "cases.json")))!.AsObject();
    }

    private static Dictionary<string, string> PemTexts()
    {
        Issued weak = Middle.Company("EMPRESA FRACA INVENTADA", Issued.NewRsaKey(1024));
        Issued stranger = Middle.Company("OUTRA EMPRESA INVENTADA");
        string own = Convert.ToHexString(((ECDsa)Company.Key).ExportParameters(includePrivateParameters: true).D!);
        string middle = Middle.CertificatePem;
        int first = middle.IndexOf('\n', StringComparison.Ordinal) + 1;
        var all = new Dictionary<string, string>
        {
            ["root"] = Root.CertificatePem,
            ["middle"] = middle,
            ["brokenMiddle"] = middle[..first] + "AAAA" + middle[(first + 20)..],
            ["company"] = Company.CertificatePem,
            ["stranger"] = stranger.CertificatePem,
            ["serverRoot"] = ServerRoot.CertificatePem,
            ["companyKey"] = Company.KeyPem,
            ["companyKeyEncrypted"] = Company.Key.ExportEncryptedPkcs8PrivateKeyPem("invented", new PbeParameters(PbeEncryptionAlgorithm.Aes256Cbc, HashAlgorithmName.SHA256, 1000)),
            ["strangerKey"] = stranger.KeyPem,
            ["rsaKey"] = Issued.NewRsaKey(2048).ExportPkcs8PrivateKeyPem(),
            ["weak"] = weak.CertificatePem,
            ["weakKey"] = weak.KeyPem,
            ["damaged"] = Company.DamagedPem("30", "31", 4),
            ["damagedKey"] = Company.DamagedKeyPem($"0420{own}", $"0420{own[..^1]}{Convert.ToInt32(own[^1..], 16) ^ 1:X}"),
            ["badCurveKey"] = Company.DamagedKeyPem("2A8648CE3D030107", "2A8648CE3D030109"),
            ["badVersion"] = Company.DamagedPem("A003020102", "A003020109"),
        };
        foreach ((string name, JsonNode? text) in All["pemTexts"]!.AsObject())
        {
            all[name] = (string)text!;
        }

        // A text goes right after another one: each ends its last line.
        return all.ToDictionary(pair => pair.Key, pair => pair.Value.TrimEnd('\n') + "\n");
    }

    /// <summary>The cases of a list that C# can run.</summary>
    internal static IEnumerable<JsonObject> Of(string name) =>
        All[name]!.AsArray().Select(each => each!.AsObject()).Where(each => each["needs"] is not JsonArray needs || needs.All(need => Can.Contains((string)need!)));

    internal static JsonObject Find(string name, string id) => Of(name).Single(each => (string)each["id"]! == id);

    /// <summary>A value of a case, with the PEM in the place of its names.</summary>
    private static string? TextOf(JsonNode? value) =>
        value is JsonObject named ? string.Concat(named["pem"]!.AsArray().Select(name => Pems[(string)name!])) : (string?)value;

    private static JsonObject Merged(params JsonNode?[] parts)
    {
        var all = new JsonObject();
        foreach ((string name, JsonNode? value) in parts.OfType<JsonObject>().SelectMany(part => part))
        {
            all[name] = value?.DeepClone();
        }

        return all;
    }

    /// <summary>Calls a function with its good request and the change, or with no request for a null change.</summary>
    internal static async Task<object?> CallAsync(string fn, JsonNode? change, ReceivedInvoiceOptions? options)
    {
        JsonObject fields = Merged(All["base"]!["request"], All["base"]![fn], change);
        string? Text(string name) => TextOf(fields[name]);
        ReceivedInvoiceEnvironment? environment = (string?)fields["environment"] switch
        {
            null => null,
            "production" => ReceivedInvoiceEnvironment.Production,
            "test" => ReceivedInvoiceEnvironment.Test,
            _ => (ReceivedInvoiceEnvironment)9,
        };
        string certificate = Text("certificatePem")!, key = Text("privateKeyPem")!, taxId = Text("taxId")!;
        string? state = Text("stateCode");
        return fn switch
        {
            "listSince" => await ReceivedInvoice.ListSinceAsync(change is null ? null! : new ListSinceRequest { CertificatePem = certificate, PrivateKeyPem = key, TaxId = taxId, Environment = environment, StateCode = state, AfterNsu = Text("afterNsu") }, options).ConfigureAwait(true),
            "getByNsu" => await ReceivedInvoice.GetByNsuAsync(change is null ? null! : new GetByNsuRequest { CertificatePem = certificate, PrivateKeyPem = key, TaxId = taxId, Environment = environment, StateCode = state, Nsu = Text("nsu")! }, options).ConfigureAwait(true),
            _ => await ReceivedInvoice.GetByKeyAsync(change is null ? null! : new GetByKeyRequest { CertificatePem = certificate, PrivateKeyPem = key, TaxId = taxId, Environment = environment, StateCode = state, Key = Text("key")! }, options).ConfigureAwait(true),
        };
    }

    /// <summary>The options of a case, with a base URL for the fake server there. Null when no Uri can hold the address.</summary>
    internal static ReceivedInvoiceOptions? OptionsOf(string? baseUrl, JsonNode? change = null)
    {
        JsonObject fields = baseUrl is null ? Merged(change) : Merged(new JsonObject { ["baseUrl"] = baseUrl }, All["base"]!["options"], change);
        Uri? address = null;
        if (TextOf(fields["baseUrl"]) is { } text && !Uri.TryCreate(text, UriKind.RelativeOrAbsolute, out address))
        {
            return null;
        }

        var options = new ReceivedInvoiceOptions { BaseUrl = address, ServerCaPem = TextOf(fields["serverCaPem"]) };
        return fields["timeout"] is { } seconds ? options with { Timeout = TimeSpan.FromSeconds((double)seconds) } : options;
    }

    /// <summary>The text of a reply or a document.</summary>
    internal static string RecipeText(JsonObject recipe)
    {
        string text = (string)recipe["text"]!;
        text = (string?)All["texts"]![text] ?? text;
        foreach (JsonNode? pair in recipe["replace"]?.AsArray() ?? [])
        {
            text = ReplacedOnce(text, (string)pair![0]!, (string)pair[1]!);
        }

        if (recipe["fill"] is JsonArray fill)
        {
            text = ReplacedOnce(text, (string)fill[0]!, string.Concat(Enumerable.Repeat((string)fill[1]!, (int)fill[2]!)));
        }

        int missing = ((int?)recipe["padTo"] ?? 0) - Encoding.UTF8.GetByteCount(text);
        return text + new string(' ', Math.Max(0, missing));
    }

    private static string ReplacedOnce(string text, string from, string to)
    {
        int at = text.IndexOf(from, StringComparison.Ordinal);
        Assert.True(at >= 0, $"there is no {from}");
        return string.Concat(text.AsSpan(0, at), to, text.AsSpan(at + from.Length));
    }

    private static string Zipped(JsonObject document)
    {
        string Attribute(string name, string key, string usual) =>
            document.TryGetPropertyValue(key, out JsonNode? value) ? value is null ? "" : $" {name}=\"{value}\"" : $" {name}=\"{usual}\"";
        string? content = (string?)document["content"];
        if (content is null)
        {
            using var packed = new MemoryStream();
            using (var gzip = new GZipStream(packed, CompressionLevel.Fastest))
            {
                gzip.Write(Encoding.UTF8.GetBytes(RecipeText(document)));
            }

            // For an empty text .NET writes no gzip at all, so this is one.
            content = Convert.ToBase64String(packed.ToArray() is { Length: > 0 } bytes ? bytes : Convert.FromHexString("1F8B080000000000000303000000000000000000"));
        }

        return $"<docZip{Attribute("NSU", "nsu", "000000000000007")}{Attribute("schema", "schema", "x_v1.01.xsd")}>{content}</docZip>";
    }

    /// <summary>Makes the fake server give the reply of a case.</summary>
    internal static void Serve(ReceivedInvoiceServer server, JsonObject recipe)
    {
        string documents = string.Concat((recipe["documents"]?.AsArray() ?? []).Select(each => Zipped(each!.AsObject())));
        string headers = string.Concat((recipe["headers"]?.AsObject() ?? []).Select(each => $"{each.Key}: {each.Value}\r\n"));
        server.Serve((int?)recipe["status"] ?? 200, headers, RecipeText(recipe).Replace("{documents}", documents, StringComparison.Ordinal));
    }

    /// <summary>Compares a result with the one of a case, where an xml of "sent" is the text of that document.</summary>
    internal static void CheckResult(JsonNode? expected, object? result, JsonObject reply)
    {
        JsonNode? wanted = expected?.DeepClone();
        JsonNode?[] documents = wanted?["documents"] is JsonArray several ? [.. several] : [wanted];
        foreach ((JsonNode? document, int i) in documents.Select((each, i) => (each, i)))
        {
            if ((string?)document?["xml"] == "sent")
            {
                document!["xml"] = RecipeText(reply["documents"]![i]!.AsObject());
            }
        }

        JsonNode? got = JsonSerializer.SerializeToNode(result, AsSpec);
        Assert.True(JsonNode.DeepEquals(wanted, got), $"expected {Start(wanted)}\n but was {Start(got)}");
    }

    private static string Start(JsonNode? value) => value?.ToJsonString() is { Length: > 2000 } text ? text[..2000] : value?.ToJsonString() ?? "null";

    /// <summary>The error of a call, which shows nothing secret, not in its causes either (receivedInvoice.R10).</summary>
    internal static async Task<BrasilInterfaceApiException> RefusedAsync(Func<Task> call)
    {
        BrasilInterfaceApiException error = await Assert.ThrowsAsync<BrasilInterfaceApiException>(call).ConfigureAwait(true);
        string shown = $"{error} {error.Field} {error.Rule} {error.Function} {JsonSerializer.Serialize(error.Data)}";
        Assert.DoesNotContain(Hidden, each => shown.Contains(each, StringComparison.Ordinal));
        Assert.Null(error.InnerException);
        return error;
    }

    /// <summary>Compares an error with the one of a case. An error with no rule there may have any.</summary>
    internal static void CheckError(JsonNode expected, BrasilInterfaceApiException error)
    {
        Assert.Equal((string?)expected["kind"], JsonNamingPolicy.SnakeCaseLower.ConvertName(error.Kind.ToString()));
        Assert.Equal((string?)expected["rule"] ?? error.Rule, error.Rule);
        Assert.Equal((string?)expected["field"], error.Field);
        Assert.Equal((double?)expected["retryAfter"], error.RetryAfter?.TotalSeconds);
        Assert.All(expected["says"]?.AsArray() ?? [], text => Assert.Contains(text!.ToString(), error.Message, StringComparison.Ordinal));
        Assert.All(expected["saysNot"]?.AsArray() ?? [], text => Assert.DoesNotContain(text!.ToString(), error.Message, StringComparison.Ordinal));
    }
}
