using System.Linq;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace BrasilInterface;

/// <summary>
/// Reads the JSON body of a Pix API notification (pixBody.ts). Text that is not one JSON object, or any other wrong shape, is
/// invalid_input with the rule of the function. A field the function does not read is ignored.
/// </summary>
internal sealed class PixBody(string fn, string rule)
{
    private static readonly Regex AmountForm = new(@"\A[0-9]{1,10}\.[0-9]{2}\z", RegexOptions.CultureInvariant);
    private const int MaxCodePoints = 1_000_000; // the cap of the body, in place of C-NORM-8

    /// <summary>The invalid_input error for the body or a field, with the rule of the function unless another is given.</summary>
    public BrasilInterfaceException Bad(string what, string? ruleId = null) =>
        new(ErrorKind.InvalidInput, fn, fn.Split('.')[0] + "." + (ruleId ?? rule), $"{fn}: bad {what}");

    /// <summary>
    /// The body as a JSON document, which the caller disposes. Text that is not one JSON object is invalid_input, and so is a
    /// body of more than 1,000,000 code points, counted before it is parsed.
    /// </summary>
    public JsonDocument Parse(string? body)
    {
        if (body is null || !Text.IsWellFormed(body) || (body.Length > MaxCodePoints && DocumentScan.CodePoints(body, 0, body.Length) > MaxCodePoints))
        {
            throw Bad("body");
        }

        JsonDocument doc;
        try
        {
            doc = JsonDocument.Parse(body);
        }
        catch (JsonException)
        {
            throw Bad("body");
        }

        if (doc.RootElement.ValueKind == JsonValueKind.Object)
        {
            return doc;
        }

        doc.Dispose();
        throw Bad("body");
    }

    /// <summary>The objects of a list, or null when the list is absent or null. A value that is not a list breaks <paramref name="ruleId"/>.</summary>
    public List<JsonElement>? Items(JsonElement node, string name, string? ruleId = null)
    {
        if (Field(node, name) is not { } value)
        {
            return null;
        }

        return value.ValueKind == JsonValueKind.Array
            ? value.EnumerateArray().Select(item => AsObject(item, name)).ToList()
            : throw Bad(name, ruleId);
    }

    /// <summary>An object inside the node, or null when it is absent or null.</summary>
    public JsonElement? Child(JsonElement? node, string name) =>
        Field(node, name) is { } value ? AsObject(value, name) : null;

    /// <summary>The text of a field, or null when it is absent or null. An empty text, or one that is not text, is invalid_input.</summary>
    public string? Optional(JsonElement? node, string name)
    {
        if (Field(node, name) is not { } value)
        {
            return null;
        }

        string text = value.ValueKind == JsonValueKind.String ? Str(value, name) : throw Bad(name);
        return text.Length > 0 ? text : throw Bad(name);
    }

    /// <summary>The text of a field that must be there.</summary>
    public string Required(JsonElement node, string name) => Optional(node, name) ?? throw Bad(name);

    /// <summary>An amount in reais, as it comes, or null when it is absent or null. Any other form is invalid_input.</summary>
    public string? OptionalAmount(JsonElement? node, string name)
    {
        string? value = Optional(node, name);
        return value is null || AmountForm.IsMatch(value) ? value : throw Bad(name);
    }

    /// <summary>An amount in reais that must be there.</summary>
    public string Amount(JsonElement node, string name)
    {
        string text = Required(node, name);
        return AmountForm.IsMatch(text) ? text : throw Bad(name);
    }

    private static JsonElement? Field(JsonElement? node, string name) =>
        node is { } obj && obj.TryGetProperty(name, out JsonElement value) && value.ValueKind != JsonValueKind.Null ? value : null;

    private JsonElement AsObject(JsonElement value, string name) =>
        value.ValueKind == JsonValueKind.Object ? value : throw Bad(name);

    /// <summary>The text of a JSON string. A lone surrogate escape makes GetString throw, which is invalid_input too.</summary>
    private string Str(JsonElement value, string name)
    {
        try
        {
            return value.GetString()!;
        }
        catch (InvalidOperationException)
        {
            throw Bad(name);
        }
    }
}
