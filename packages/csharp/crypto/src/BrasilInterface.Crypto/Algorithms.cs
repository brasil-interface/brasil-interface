using System.Formats.Asn1;
using System.Numerics;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;

namespace BrasilInterface.Crypto;

/// <summary>
/// The signature algorithms and keys a certificate chain may use (icpCertificate.R3). It is a list of what passes, read
/// from the certificate itself, because one algorithm has many names and each system knows other ones.
/// </summary>
internal static class Algorithms
{
    private const string Rsa = "1.2.840.113549.1.1.1";
    private const string RsaPss = "1.2.840.113549.1.1.10";
    private const string Mgf1 = "1.2.840.113549.1.1.8";
    private const string Ec = "1.2.840.10045.2.1";

    /// <summary>SHA-256, SHA-384 and SHA-512, with RSA PKCS #1 v1.5 and with ECDSA.</summary>
    private static readonly HashSet<string> Signatures = new(StringComparer.Ordinal)
    {
        "1.2.840.113549.1.1.11", "1.2.840.113549.1.1.12", "1.2.840.113549.1.1.13",
        "1.2.840.10045.4.3.2", "1.2.840.10045.4.3.3", "1.2.840.10045.4.3.4",
    };

    private static readonly HashSet<string> Hashes = new(StringComparer.Ordinal)
    {
        "2.16.840.1.101.3.4.2.1", "2.16.840.1.101.3.4.2.2", "2.16.840.1.101.3.4.2.3",
    };

    private static readonly HashSet<string> Curves = new(StringComparer.Ordinal)
    {
        "1.2.840.10045.3.1.7", "1.3.132.0.34", "1.3.132.0.35",
    };

    public static bool SignatureAllowed(X509Certificate2 cert)
    {
        var certificate = new AsnReader(cert.RawDataMemory, AsnEncodingRules.DER).ReadSequence();
        var signed = certificate.ReadSequence();
        var outer = certificate.PeekEncodedValue();
        if (signed.PeekTag() is { TagClass: TagClass.ContextSpecific, TagValue: 0 })
        {
            signed.ReadEncodedValue(); // the version
        }
        signed.ReadInteger(); // the serial number
        if (!signed.ReadEncodedValue().Span.SequenceEqual(outer.Span))
        {
            throw new CryptographicException("two signature algorithms");
        }
        var algorithm = certificate.ReadSequence();
        var oid = algorithm.ReadObjectIdentifier();
        return oid == RsaPss ? algorithm.HasData && PssAllowed(algorithm.ReadSequence()) : Signatures.Contains(oid);
    }

    /// <summary>A hash that is left out is SHA-1, which is not on the list.</summary>
    private static bool PssAllowed(AsnReader parameters)
    {
        var hashTag = new Asn1Tag(TagClass.ContextSpecific, 0, true);
        var maskTag = new Asn1Tag(TagClass.ContextSpecific, 1, true);
        if (!parameters.HasData || !parameters.PeekTag().HasSameClassAndValue(hashTag))
        {
            return false;
        }
        var hash = parameters.ReadSequence(hashTag).ReadSequence().ReadObjectIdentifier();
        if (!parameters.HasData || !parameters.PeekTag().HasSameClassAndValue(maskTag))
        {
            return false;
        }
        var mask = parameters.ReadSequence(maskTag).ReadSequence();
        return Hashes.Contains(hash)
            && mask.ReadObjectIdentifier() == Mgf1
            && Hashes.Contains(mask.ReadSequence().ReadObjectIdentifier());
    }

    public static bool KeyAllowed(X509Certificate2 cert)
    {
        var info = new AsnReader(cert.PublicKey.ExportSubjectPublicKeyInfo(), AsnEncodingRules.DER).ReadSequence();
        var algorithm = info.ReadSequence();
        var oid = algorithm.ReadObjectIdentifier();
        if (oid == Ec)
        {
            return algorithm.HasData
                && algorithm.PeekTag().HasSameClassAndValue(Asn1Tag.ObjectIdentifier)
                && Curves.Contains(algorithm.ReadObjectIdentifier());
        }
        if (oid is not (Rsa or RsaPss))
        {
            return false;
        }
        var key = new AsnReader(info.ReadBitString(out _), AsnEncodingRules.DER).ReadSequence();
        var modulus = key.ReadInteger();
        var exponent = key.ReadInteger();
        return modulus.Sign > 0
            && modulus.GetBitLength() is >= 2048 and <= 8192
            && exponent >= 3
            && exponent <= uint.MaxValue
            && !exponent.IsEven;
    }
}
