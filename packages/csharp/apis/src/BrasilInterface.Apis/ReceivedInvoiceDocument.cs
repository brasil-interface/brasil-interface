using System.IO.Compression;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml.Linq;

namespace BrasilInterface.Apis;

/// <summary>The documents of a reply of ReceivedInvoice (receivedInvoice.R5, R8, R9).</summary>
internal static class ReceivedInvoiceDocument
{
    /// <summary>The namespace of the reply and of every document.</summary>
    internal static readonly XNamespace Nfe = "http://www.portalfiscal.inf.br/nfe";

    private const int MaxDocument = Http.Mebibyte; // after gzip (receivedInvoice.R4)
    private const int MaxTags = 150_000; // receivedInvoice.R5
    private const string KeyId = "NFe";
    private static readonly string[] TaxIds = ["CNPJ", "CPF"];
    private static readonly Regex Key = new(@"\A[0-9]{6}[0-9A-Z]{12}[0-9]{26}\z", RegexOptions.CultureInvariant);
    private static readonly UTF8Encoding StrictUtf8 = new(encoderShouldEmitUTF8Identifier: false, throwOnInvalidBytes: true);

    /// <summary>What the XML of a document says.</summary>
    private sealed record Content(ReceivedDocumentType Type, string? Key = null, InvoiceSummary? Invoice = null, EventSummary? Event = null);

    /// <summary>The text at a path of NF-e elements, or null when absent, empty or there twice.</summary>
    internal static string? TextAt(XElement? start, params string[] path) =>
        Xml.ElementAt(start, Nfe, path) is { } element && Xml.TextOf(element) is { Length: > 0 } text ? text : null;

    /// <summary>The document of a docZip. One that cannot be read is Unreadable, with no error.</summary>
    internal static ReceivedDocument DocumentOf(XElement zipped)
    {
        string? xml = Unzipped(zipped);
        XElement? root = xml is null ? null : Xml.RootOf(xml, MaxTags);
        Content content = root is null ? new Content(ReceivedDocumentType.Unreadable) : ContentOf(root);
        string? key = content.Key is { } found && Key.IsMatch(found) ? found : null;
        return new ReceivedDocument(zipped.Attribute("NSU")?.Value, zipped.Attribute("schema")?.Value, content.Type, xml, key, content.Invoice, content.Event);
    }

    /// <summary>The text of a docZip, or null for bad base64, gzip or UTF-8, or one too long.</summary>
    private static string? Unzipped(XElement zipped)
    {
        try
        {
            // The decoder of .NET skips the four spaces of XML, and no other.
            return Gunzip(Convert.FromBase64String(Xml.TextOf(zipped) ?? "")) is { } bytes ? StrictUtf8.GetString(bytes) : null;
        }
        catch (Exception e) when (e is FormatException or InvalidDataException or DecoderFallbackException)
        {
            return null;
        }
    }

    /// <summary>
    /// The text of a gzip of one or more members, or null when it is over the limit or not whole.
    /// GZipStream says nothing of a gzip that is cut or has bytes after its end. So it reads it again with one more member at the end: only after a whole gzip does that one add its byte.
    /// </summary>
    private static byte[]? Gunzip(byte[] packed)
    {
        byte[] text = UpToTheLimit(packed);
        return packed.Length > 0 && text.Length <= MaxDocument && UpToTheLimit([.. packed, .. OneByte()]).Length == text.Length + 1 ? text : null;
    }

    /// <summary>What a gzip has, up to two bytes over the limit, so a gzip bomb stops there.</summary>
    private static byte[] UpToTheLimit(byte[] packed)
    {
        using var gzip = new GZipStream(new MemoryStream(packed), CompressionMode.Decompress);
        byte[] buffer = new byte[MaxDocument + 2];
        return buffer[..gzip.ReadAtLeast(buffer, buffer.Length, throwOnEndOfStream: false)];
    }

    private static byte[] OneByte()
    {
        using var packed = new MemoryStream();
        using (var gzip = new GZipStream(packed, CompressionLevel.Fastest))
        {
            gzip.WriteByte(0);
        }

        return packed.ToArray();
    }

    private static Content ContentOf(XElement root) => root.Name.Namespace != Nfe ? new Content(ReceivedDocumentType.Other) : root.Name.LocalName switch
    {
        "nfeProc" => InvoiceOf(root),
        "resNFe" => new Content(
            ReceivedDocumentType.InvoiceSummary,
            TextAt(root, "chNFe"),
            Invoice: SummaryOf(TaxIdAt(root), TextAt(root, "xNome"), TextAt(root, "dhEmi"), TextAt(root, "vNF"), SummaryStatus(TextAt(root, "cSitNFe")))),
        "procEventoNFe" => EventOf(root),
        "resEvento" => new Content(
            ReceivedDocumentType.EventSummary,
            TextAt(root, "chNFe"),
            Event: HappeningOf(TextAt(root, "tpEvento"), TextAt(root, "nSeqEvento"), TextAt(root, "xEvento"), TextAt(root, "dhEvento"), TextAt(root, "nProt"))),
        _ => new Content(ReceivedDocumentType.Other),
    };

    private static Content InvoiceOf(XElement root)
    {
        XElement? info = Xml.ElementAt(root, Nfe, "NFe", "infNFe");
        XElement? issuer = Xml.ElementAt(info, Nfe, "emit");
        string id = info?.Attribute("Id")?.Value ?? "";
        return new Content(
            ReceivedDocumentType.Invoice,
            id.StartsWith(KeyId, StringComparison.Ordinal) ? id[KeyId.Length..] : null,
            Invoice: SummaryOf(TaxIdAt(issuer), TextAt(issuer, "xNome"), TextAt(info, "ide", "dhEmi"), TextAt(info, "total", "ICMSTot", "vNF"), ProtocolStatus(TextAt(root, "protNFe", "infProt", "cStat"))));
    }

    private static Content EventOf(XElement root)
    {
        XElement? info = Xml.ElementAt(root, Nfe, "evento", "infEvento");
        // The protocol of the event itself: detEvento may have the one of the invoice.
        string? protocol = TextAt(root, "retEvento", "infEvento", "nProt");
        return new Content(
            ReceivedDocumentType.Event,
            TextAt(info, "chNFe"),
            Event: HappeningOf(TextAt(info, "tpEvento"), TextAt(info, "nSeqEvento"), TextAt(info, "detEvento", "descEvento"), TextAt(info, "dhEvento"), protocol));
    }

    /// <summary>The cStat of a protocol: MOC 7.0, Anexo I, 4.4.1 and 4.4.3.</summary>
    private static InvoiceStatus? ProtocolStatus(string? code) => code switch
    {
        "100" or "150" => InvoiceStatus.Authorized,
        "101" or "151" => InvoiceStatus.Cancelled,
        "110" or "301" or "302" or "303" => InvoiceStatus.Denied,
        _ => null,
    };

    /// <summary>The cSitNFe of a summary: NT 2014.002, 3.11.1.</summary>
    private static InvoiceStatus? SummaryStatus(string? code) => code switch
    {
        "1" => InvoiceStatus.Authorized,
        "2" => InvoiceStatus.Denied,
        "3" => InvoiceStatus.Cancelled,
        _ => null,
    };

    /// <summary>The CNPJ or the CPF. A layout has one of them, so both is a field there twice.</summary>
    private static string? TaxIdAt(XElement? start)
    {
        string[] names = start is null ? [] : [.. TaxIds.Where(name => start.Element(Nfe + name) is not null)];
        return names.Length == 1 ? TextAt(start, names[0]) : null;
    }

    /// <summary>The fields of an invoice, or null when one has no value (receivedInvoice.R9).</summary>
    private static InvoiceSummary? SummaryOf(string? taxId, string? name, string? issuedAt, string? total, InvoiceStatus? status) =>
        taxId is null || name is null || issuedAt is null || total is null ? null : new InvoiceSummary(taxId, name, issuedAt, total, status);

    /// <summary>The fields of an event, or null when one has no value (receivedInvoice.R9).</summary>
    private static EventSummary? HappeningOf(string? code, string? sequence, string? description, string? occurredAt, string? protocol) =>
        code is null || sequence is null || description is null || occurredAt is null || protocol is null ? null : new EventSummary(code, sequence, description, occurredAt, protocol);
}
