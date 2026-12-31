using System.Formats.Asn1;
using System.Security.Cryptography;
using System.Security.Cryptography.Pkcs;
using System.Security.Cryptography.X509Certificates;

namespace BrasilInterface.Crypto;

/// <summary>A signed attribute, with its values as they are in the file.</summary>
internal sealed record CmsAttribute(string Oid, IReadOnlyList<ReadOnlyMemory<byte>> Values);

/// <summary>A signer as it is in the file. Without signed attributes, or with an empty set, the list is empty.</summary>
internal sealed record CmsFileSigner(
    ReadOnlyMemory<byte> Id,
    CmsAlgorithm Hash,
    IReadOnlyList<ReadOnlyMemory<byte>> SignedAttributes,
    CmsAlgorithm SignatureAlgorithm,
    byte[] Signature,
    bool HasUnsignedAttributes);

/// <summary>
/// The structure of a detached signature (cmsSignature.R1 and R2). SignedCms alone drops what follows the file, takes the
/// first certificate that fits and hides the attributes, so this reads them, and SignedCms checks the signature.
/// </summary>
internal sealed class CmsSignatureFile : IDisposable
{
    private const string SignedData = "1.2.840.113549.1.7.2";
    private const string Data = "1.2.840.113549.1.7.1";
    private const int MaxDepth = 50;
    private const int MaxSerialBytes = 21; // RFC 5280 allows 20, and a leading zero is one more

    private static readonly Asn1Tag Tag0 = new(TagClass.ContextSpecific, 0);
    private static readonly Asn1Tag Tag1 = new(TagClass.ContextSpecific, 1);

    private readonly List<X509Certificate2> _certificates = [];

    public IReadOnlyList<CmsFileSigner> Signers { get; }

    public IReadOnlyList<X509Certificate2> Certificates => _certificates;

    public CmsSignatureFile(ReadOnlyMemory<byte> file)
    {
        try
        {
            CheckDepth(file.Span, 1);
            Signers = Read(new AsnReader(file, AsnEncodingRules.BER));
        }
        catch (Exception ex)
        {
            Dispose();
            if (IcpCertificate.IsMalformed(ex)) throw Bad("signature is not one CMS SignedData", "R1");
            throw;
        }
        // A copy that anyone can make of one signature, whatever certificate it names.
        if (Signers.DistinctBy(s => Convert.ToHexString(s.Signature)).Count() < Signers.Count)
        {
            Dispose();
            throw Bad("signature has the same signature twice", "R2");
        }
    }

    public void Dispose() => _certificates.ForEach(c => c.Dispose());

    private static BrasilInterfaceCryptoException Bad(string message, string rule) =>
        new(CryptoErrorKind.InvalidInput, CmsSignature.Function, message, "cmsSignature." + rule, "signature");

    /// <summary>Goes through every value that is made of others, before any library reads the file.</summary>
    private static void CheckDepth(ReadOnlySpan<byte> data, int depth)
    {
        while (!data.IsEmpty)
        {
            var tag = AsnDecoder.ReadEncodedValue(data, AsnEncodingRules.BER, out var start, out var length, out var size);
            if (tag.IsConstructed)
            {
                if (depth > MaxDepth) throw new AsnContentException("too deep");
                CheckDepth(data.Slice(start, length), depth + 1);
            }
            data = data[size..];
        }
    }

    private List<CmsFileSigner> Read(AsnReader file)
    {
        var info = file.ReadSequence();
        file.ThrowIfNotEmpty();
        if (info.ReadObjectIdentifier() != SignedData) throw new AsnContentException("not SignedData");
        var explicitData = info.ReadSequence(Tag0);
        info.ThrowIfNotEmpty();
        var data = explicitData.ReadSequence();
        explicitData.ThrowIfNotEmpty();

        data.ReadInteger(); // the version
        data.ReadSetOf(); // digestAlgorithms
        var encapsulated = data.ReadSequence();
        var type = encapsulated.ReadObjectIdentifier();
        if (encapsulated.HasData) throw Bad("signature must be detached", "R2");
        if (type != Data) throw Bad("content type must be id-data", "R2");
        var certificates = ReadOptionalSet(data, Tag0);
        ReadOptionalSet(data, Tag1); // revocation lists
        var infos = ReadAll(data.ReadSetOf());
        data.ThrowIfNotEmpty();

        if (infos.Count is 0 or > CmsSignature.MaxSigners) throw Bad("signature must have 1 to 16 signers", "R2");
        // A certificate is a SEQUENCE. The other choices, such as an attribute certificate, have a tag.
        certificates.RemoveAll(c => !Asn1Tag.Decode(c.Span, out _).HasSameClassAndValue(Asn1Tag.Sequence));
        if (certificates.Count > CmsSignature.MaxCertificates) throw Bad("signature has too many certificates", "R2");

        foreach (var der in certificates)
        {
            CheckCertificate(der);
            var certificate = X509CertificateLoader.LoadCertificate(der.Span);
            _certificates.Add(certificate);
            // Every comparison is of these bytes, so they are the ones of the file.
            if (!certificate.RawDataMemory.Span.SequenceEqual(der.Span)) throw new CryptographicException("not DER");
        }
        return infos.ConvertAll(ReadSigner);
    }

    /// <summary>
    /// Before anything uses a certificate, its shell must be DER and its serial number short (cmsSignature.R1). Windows
    /// loads one with a shell that is not DER, and SignedCms takes a time that grows with the square of the serial number.
    /// </summary>
    private static void CheckCertificate(ReadOnlyMemory<byte> der)
    {
        var certificate = new AsnReader(der, AsnEncodingRules.DER).ReadSequence();
        var signed = certificate.ReadSequence();
        certificate.ReadSequence(); // the algorithm
        certificate.ReadBitString(out _);
        certificate.ThrowIfNotEmpty();
        if (signed.PeekTag().HasSameClassAndValue(Tag0)) signed.ReadEncodedValue(); // the version
        if (signed.ReadIntegerBytes().Length > MaxSerialBytes) throw new AsnContentException("serial number too long");
        ExtensionCheck.Check(der);
    }

    private static CmsFileSigner ReadSigner(ReadOnlyMemory<byte> encoded)
    {
        var info = new AsnReader(encoded, AsnEncodingRules.BER).ReadSequence();
        info.ReadInteger(); // the version
        var id = info.ReadEncodedValue();
        var hash = CmsAlgorithm.Read(info);
        var signedAttributes = ReadOptionalSet(info, Tag0);
        var algorithm = CmsAlgorithm.Read(info);
        var signature = info.ReadOctetString();
        var unsigned = ReadOptionalSet(info, Tag1);
        info.ThrowIfNotEmpty();
        return new CmsFileSigner(id, hash, signedAttributes, algorithm, signature, unsigned.Count > 0);
    }

    private static List<ReadOnlyMemory<byte>> ReadOptionalSet(AsnReader reader, Asn1Tag tag) =>
        reader.HasData && reader.PeekTag().HasSameClassAndValue(tag) ? ReadAll(reader.ReadSetOf(tag)) : [];

    private static List<ReadOnlyMemory<byte>> ReadAll(AsnReader set)
    {
        var values = new List<ReadOnlyMemory<byte>>();
        while (set.HasData) values.Add(set.ReadEncodedValue());
        return values;
    }

    /// <summary>Throws for one that is not an attribute.</summary>
    public static CmsAttribute ReadAttribute(ReadOnlyMemory<byte> encoded)
    {
        var reader = new AsnReader(encoded, AsnEncodingRules.BER);
        var attribute = reader.ReadSequence();
        var oid = attribute.ReadObjectIdentifier();
        var values = ReadAll(attribute.ReadSetOf());
        attribute.ThrowIfNotEmpty();
        return new CmsAttribute(oid, values);
    }

    /// <summary>The certificates that a signer names, each different one once (cmsSignature.R5).</summary>
    public List<X509Certificate2> Named(CmsFileSigner signer)
    {
        var id = new AsnReader(signer.Id, AsnEncodingRules.BER);
        Func<X509Certificate2, bool> names;
        try
        {
            if (id.PeekTag().HasSameClassAndValue(Tag0))
            {
                var key = id.ReadOctetString(Tag0);
                // Only the extension counts: SignedCms also takes a hash of the key.
                names = c => c.Extensions.OfType<X509SubjectKeyIdentifierExtension>()
                    .Any(e => e.SubjectKeyIdentifierBytes.Span.SequenceEqual(key));
            }
            else
            {
                var pair = id.ReadSequence();
                var issuer = new X500DistinguishedName(pair.ReadEncodedValue().Span);
                var serial = pair.ReadIntegerBytes();
                pair.ThrowIfNotEmpty();
                names = c => c.SerialNumberBytes.Span.SequenceEqual(serial.Span) && c.IssuerName.Name == issuer.Name;
            }
        }
        catch (Exception ex) when (IcpCertificate.IsMalformed(ex))
        {
            return []; // an identifier that cannot be read names no certificate
        }
        return Certificates.Where(c => Matches(c, names)).DistinctBy(c => Convert.ToHexString(c.RawDataMemory.Span)).ToList();
    }

    private static bool Matches(X509Certificate2 certificate, Func<X509Certificate2, bool> names)
    {
        try
        {
            return names(certificate);
        }
        catch (Exception ex) when (IcpCertificate.IsMalformed(ex))
        {
            return false;
        }
    }

    /// <summary>
    /// Checks the signature with the key of this certificate, and nothing else of it. SignedCms gets one signer, with no
    /// unsigned attributes, and one certificate that the signer names, so it has no other to choose. The attributes go in
    /// the order of DER, because SignedCms also takes a signature over the order of the file.
    /// </summary>
    public static bool SignatureMatches(CmsFileSigner signer, X509Certificate2 certificate, ContentInfo content)
    {
        try
        {
            var signed = new SignedCms(content, detached: true);
            signed.Decode(WithOneSigner(signer, certificate));
            signed.SignerInfos[0].CheckSignature(verifySignatureOnly: true);
            return true;
        }
        catch (Exception ex) when (IcpCertificate.IsMalformed(ex))
        {
            return false;
        }
    }

    private static byte[] WithOneSigner(CmsFileSigner signer, X509Certificate2 certificate)
    {
        var writer = new AsnWriter(AsnEncodingRules.DER);
        using (writer.PushSequence())
        {
            writer.WriteObjectIdentifier(SignedData);
            using (writer.PushSequence(Tag0))
            using (writer.PushSequence())
            {
                writer.WriteInteger(1);
                using (writer.PushSetOf()) signer.Hash.Write(writer);
                using (writer.PushSequence()) writer.WriteObjectIdentifier(Data);
                using (writer.PushSetOf(Tag0)) writer.WriteEncodedValue(certificate.RawDataMemory.Span);
                using (writer.PushSetOf()) WriteSigner(writer, signer, certificate);
            }
        }
        return writer.Encode();
    }

    private static void WriteSigner(AsnWriter writer, CmsFileSigner signer, X509Certificate2 certificate)
    {
        using (writer.PushSequence())
        {
            writer.WriteInteger(1);
            using (writer.PushSequence())
            {
                writer.WriteEncodedValue(certificate.IssuerName.RawData);
                writer.WriteInteger(certificate.SerialNumberBytes.Span);
            }
            signer.Hash.Write(writer);
            using (writer.PushSetOf(Tag0))
            {
                foreach (var (oid, values) in signer.SignedAttributes.Select(ReadAttribute))
                {
                    using (writer.PushSequence())
                    {
                        writer.WriteObjectIdentifier(oid);
                        using (writer.PushSetOf())
                        {
                            foreach (var value in values) writer.WriteEncodedValue(value.Span);
                        }
                    }
                }
            }
            signer.SignatureAlgorithm.Write(writer);
            writer.WriteOctetString(signer.Signature);
        }
    }
}
