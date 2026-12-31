using System.Xml;
using System.Xml.Linq;

namespace BrasilInterface.Apis;

/// <summary>XML read with the parser of .NET. It takes no DOCTYPE and opens nothing (receivedInvoice.R5).</summary>
internal static class Xml
{
    private const char ByteOrderMark = '\uFEFF';
    private static readonly XmlReaderSettings Closed = new() { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null };

    /// <summary>The root, or null for text that is not well-formed or has a DOCTYPE. The encoding the text declares does not count, and one byte order mark is skipped.</summary>
    internal static XElement? RootOf(string text)
    {
        using var source = new StringReader(text.StartsWith(ByteOrderMark) ? text[1..] : text);
        using var reader = XmlReader.Create(source, Closed);
        try
        {
            return XDocument.Load(reader, LoadOptions.PreserveWhitespace).Root;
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
