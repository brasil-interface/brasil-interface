using System.Formats.Asn1;

namespace BrasilInterface.Crypto;

/// <summary>
/// Refuses the extensions that some versions of OpenSSL are slow with. It only reads their structure.
/// Older versions of OpenSSL copy the name of the issuer once for each nameRelativeToCRLIssuer, already when .NET loads
/// the certificate, so 38 kB take seconds and hundreds of megabytes (CVE-2026-35189). ICP-Brasil uses only full addresses.
/// An address family twice in the IP address blocks is the other one (CVE-2026-120664): RFC 3779, section 2.2.3.3, allows
/// each only once.
/// </summary>
internal static class ExtensionCheck
{
    private const string DistributionPoints = "2.5.29.31";
    private const string AddressBlocks = "1.3.6.1.5.5.7.1.7";
    private static readonly Asn1Tag Tag0 = new(TagClass.ContextSpecific, 0);
    private static readonly Asn1Tag Tag1 = new(TagClass.ContextSpecific, 1);
    private static readonly Asn1Tag Tag3 = new(TagClass.ContextSpecific, 3);

    /// <summary>
    /// Throws for a certificate with such a name or a family twice, or whose way to them is not DER (icpCertificate.R1). To
    /// be called before the certificate is loaded.
    /// </summary>
    public static void Check(ReadOnlyMemory<byte> der)
    {
        // The loader looks for PEM text inside what it cannot read as DER, and this did not check that certificate.
        if (der.Span.IndexOf("-----BEGIN "u8) >= 0) throw new AsnContentException("PEM inside a certificate");
        var file = new AsnReader(der, AsnEncodingRules.DER);
        var signed = file.ReadSequence().ReadSequence();
        file.ThrowIfNotEmpty(); // .NET leaves out what follows the certificate
        var found = 0;
        while (signed.HasData)
        {
            if (!signed.PeekTag().HasSameClassAndValue(Tag3))
            {
                signed.ReadEncodedValue();
                continue;
            }
            var extensions = signed.ReadSequence(Tag3).ReadSequence();
            while (extensions.HasData)
            {
                var extension = extensions.ReadSequence();
                var oid = extension.ReadObjectIdentifier();
                if (oid is not (DistributionPoints or AddressBlocks)) continue;
                if (oid == DistributionPoints && ++found > 1) throw new AsnContentException("an extension twice");
                if (extension.PeekTag().HasSameClassAndValue(Asn1Tag.Boolean)) extension.ReadEncodedValue(); // critical
                var value = new AsnReader(extension.ReadOctetString(), AsnEncodingRules.DER);
                if (oid == DistributionPoints) CheckPoints(value);
                else CheckFamilies(value);
            }
        }
    }

    private static void CheckFamilies(AsnReader value)
    {
        var blocks = value.ReadSequence();
        value.ThrowIfNotEmpty();
        var seen = new HashSet<string>(StringComparer.Ordinal);
        while (blocks.HasData)
        {
            var family = blocks.ReadSequence().ReadOctetString(); // AFI, and SAFI when there is one
            if (!seen.Add(Convert.ToHexString(family))) throw new AsnContentException("an address family twice");
        }
    }

    private static void CheckPoints(AsnReader value)
    {
        var points = value.ReadSequence();
        value.ThrowIfNotEmpty();
        while (points.HasData)
        {
            var point = points.ReadSequence();
            while (point.HasData)
            {
                if (!point.PeekTag().HasSameClassAndValue(Tag0))
                {
                    point.ReadEncodedValue();
                    continue;
                }
                var name = point.ReadSequence(Tag0);
                if (name.PeekTag().HasSameClassAndValue(Tag1)) throw new AsnContentException("a relative CRL name");
                name.ReadEncodedValue();
                name.ThrowIfNotEmpty();
            }
        }
    }
}
