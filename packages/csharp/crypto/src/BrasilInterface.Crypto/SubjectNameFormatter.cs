using System.Formats.Asn1;
using System.Security.Cryptography.X509Certificates;
using System.Text;

namespace BrasilInterface.Crypto;

/// <summary>Formats a certificate subject as cmsSign.R5 says.</summary>
internal static class SubjectNameFormatter
{
    // RFC 4514 section 3. Any other attribute is written as its dotted OID.
    private static readonly Dictionary<string, string> Names = new(StringComparer.Ordinal)
    {
        ["2.5.4.3"] = "CN",
        ["2.5.4.6"] = "C",
        ["2.5.4.7"] = "L",
        ["2.5.4.8"] = "ST",
        ["2.5.4.9"] = "STREET",
        ["2.5.4.10"] = "O",
        ["2.5.4.11"] = "OU",
        ["0.9.2342.19200300.100.1.1"] = "UID",
        ["0.9.2342.19200300.100.1.25"] = "DC",
    };

    private static readonly UTF8Encoding StrictUtf8 = new(encoderShouldEmitUTF8Identifier: false, throwOnInvalidBytes: true);

    internal static string Format(X500DistinguishedName name)
    {
        var rdns = new AsnReader(name.RawData, AsnEncodingRules.DER).ReadSequence();
        var parts = new List<string>();
        while (rdns.HasData)
        {
            var rdn = rdns.ReadSetOf();
            var attributes = new List<string>();
            while (rdn.HasData)
            {
                var attribute = rdn.ReadSequence();
                attributes.Add(FormatAttribute(attribute.ReadObjectIdentifier(), attribute.ReadEncodedValue()));
            }
            parts.Add(string.Join('+', attributes));
        }
        parts.Reverse();
        return string.Join(',', parts);
    }

    private static string FormatAttribute(string oid, ReadOnlyMemory<byte> der)
    {
        var known = Names.TryGetValue(oid, out var name);
        var tag = AsnDecoder.ReadEncodedValue(der.Span, AsnEncodingRules.DER, out var offset, out var length, out _);
        var text = tag == new Asn1Tag(UniversalTagNumber.UTF8String)
            || ((tag == new Asn1Tag(UniversalTagNumber.PrintableString) || tag == new Asn1Tag(UniversalTagNumber.IA5String))
                && Ascii.IsValid(der.Span.Slice(offset, length)));
        if (known && text)
        {
            try
            {
                return $"{name}={Escape(StrictUtf8.GetString(der.Span.Slice(offset, length)))}";
            }
            catch (DecoderFallbackException)
            {
                // Not valid text: written as hex below.
            }
        }
        return $"{(known ? name : oid)}=#{Convert.ToHexStringLower(der.Span)}";
    }

    // RFC 4514 section 2.4.
    private static string Escape(string value)
    {
        var escaped = new StringBuilder();
        for (var i = 0; i < value.Length; i++)
        {
            var ch = value[i];
            if (ch == '\0')
            {
                escaped.Append("\\00");
                continue;
            }
            if ("\\,+\"<>;".Contains(ch, StringComparison.Ordinal)
                || (i == 0 && (ch is ' ' or '#'))
                || (i == value.Length - 1 && ch == ' '))
            {
                escaped.Append('\\');
            }
            escaped.Append(ch);
        }
        return escaped.ToString();
    }
}
