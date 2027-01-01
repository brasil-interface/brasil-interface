using System.Xml;
using System.Xml.Linq;

namespace BrasilInterface.Apis;

/// <summary>XML read with the parser of .NET. It takes no DOCTYPE and opens nothing (receivedInvoice.R5).</summary>
internal static class Xml
{
    private const char ByteOrderMark = '\uFEFF';
    private static readonly XmlReaderSettings Closed = new() { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null };

    private const int MaxNamespaces = 1000;
    private const int MaxQuotes = 2000;
    private const int MaxDepth = 100;

    /// <summary>Whether the text is over a limit that keeps the parser fast (receivedInvoice.R5).</summary>
    private static bool IsHostile(string text, int maxTags) =>
        text.AsSpan().Count('<') > maxTags
        || text.AsSpan().Count("xmlns") > MaxNamespaces
        || text.Split('<').Any(part => part.AsSpan().Count('"') + part.AsSpan().Count('\'') > MaxQuotes);

    /// <summary>Whether an element is inside too many others. XDocument takes time quadratic in the depth, so this comes before it, and stops there.</summary>
    private static bool IsDeep(string source)
    {
        using var text = new StringReader(source);
        using var reader = XmlReader.Create(text, Closed);
        while (reader.Read())
        {
            if (reader.NodeType == XmlNodeType.Element && reader.Depth >= MaxDepth)
            {
                return true;
            }
        }

        return false;
    }

    /// <summary>The root, or null for text that is not well-formed, has a DOCTYPE or is over a limit. The encoding the text declares does not count, and one byte order mark is skipped.</summary>
    internal static XElement? RootOf(string text, int maxTags)
    {
        if (IsHostile(text, maxTags))
        {
            return null;
        }

        string source = text.StartsWith(ByteOrderMark) ? text[1..] : text;
        using var characters = new StringReader(source);
        using var reader = XmlReader.Create(characters, Closed);
        try
        {
            return IsDeep(source) ? null : XDocument.Load(reader).Root;
        }
        catch (XmlException)
        {
            return null; // its message quotes the text (receivedInvoice.R10)
        }
    }

    /// <summary>The element at a path of names, or null when a step is absent or comes twice.</summary>
    internal static XElement? ElementAt(XElement? start, XNamespace space, params string[] path)
    {
        XElement? found = start;
        foreach (string name in path)
        {
            XElement[] children = found is null ? [] : [.. found.Elements(space + name).Take(2)];
            found = children.Length == 1 ? children[0] : null;
        }

        return found;
    }

    /// <summary>The text and CDATA of an element, or null when it has a child element.</summary>
    internal static string? TextOf(XElement element) =>
        element.HasElements ? null : string.Concat(element.Nodes().OfType<XText>().Select(each => each.Value));
}
