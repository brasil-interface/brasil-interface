using System.Formats.Asn1;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;

namespace BrasilInterface.Crypto;

/// <summary>An AlgorithmIdentifier. Absent parameters equal a NULL.</summary>
internal readonly record struct CmsAlgorithm(string Oid, ReadOnlyMemory<byte> Parameters)
{
    private static readonly byte[] Null = [0x05, 0x00];

    /// <summary>With the tag of a SEQUENCE when none is given.</summary>
    public static CmsAlgorithm Read(AsnReader reader, Asn1Tag? tag = null)
    {
        var algorithm = reader.ReadSequence(tag);
        var oid = algorithm.ReadObjectIdentifier();
        var parameters = algorithm.HasData ? algorithm.ReadEncodedValue() : Null;
        algorithm.ThrowIfNotEmpty();
        return new CmsAlgorithm(oid, parameters);
    }

    public void Write(AsnWriter writer)
    {
        using (writer.PushSequence())
        {
            writer.WriteObjectIdentifier(Oid);
            writer.WriteEncodedValue(Parameters.Span);
        }
    }

    public bool HasNoParameters => Parameters.Span.SequenceEqual(Null);

    public bool Same(CmsAlgorithm other) => Oid == other.Oid && Parameters.Span.SequenceEqual(other.Parameters.Span);
}

/// <summary>The algorithms that a CMS signature may use (cmsSignature.R4).</summary>
internal static class CmsAlgorithms
{
    private const string Rsa = "1.2.840.113549.1.1.1";

    private static readonly Dictionary<string, HashAlgorithmName> Hashes = new(StringComparer.Ordinal)
    {
        ["2.16.840.1.101.3.4.2.1"] = HashAlgorithmName.SHA256,
        ["2.16.840.1.101.3.4.2.2"] = HashAlgorithmName.SHA384,
        ["2.16.840.1.101.3.4.2.3"] = HashAlgorithmName.SHA512,
    };

    /// <summary>The signature OIDs that name a hash. The other one that is accepted is rsaEncryption.</summary>
    private static readonly Dictionary<string, HashAlgorithmName> RsaWithHash = new(StringComparer.Ordinal)
    {
        ["1.2.840.113549.1.1.11"] = HashAlgorithmName.SHA256,
        ["1.2.840.113549.1.1.12"] = HashAlgorithmName.SHA384,
        ["1.2.840.113549.1.1.13"] = HashAlgorithmName.SHA512,
    };

    /// <summary>The list of cmsSignature.R4, in its order.</summary>
    private static readonly HashSet<string> Weak = new(StringComparer.Ordinal)
    {
        "1.2.840.113549.2.5", // MD5
        "1.2.840.113549.1.1.4", // MD5 with RSA
        "1.3.14.3.2.3", // MD5 with RSA
        "1.3.14.3.2.25", // MD5 with RSA
        "1.3.14.3.2.26", // SHA-1
        "1.2.840.113549.1.1.5", // SHA-1 with RSA
        "1.3.14.3.2.29", // SHA-1 with RSA
        "1.2.840.10040.4.3", // SHA-1 with DSA
        "1.3.14.3.2.27", // SHA-1 with DSA
        "1.2.840.10045.4.1", // SHA-1 with ECDSA
        "0.4.0.127.0.7.1.1.4.1.1", // SHA-1 with ECDSA, plain
    };

    /// <summary>The name in the result, such as SHA-256.</summary>
    public static string HashName(string hash) => Hashes[hash].Name!.Insert(3, "-");

    /// <summary>The digest of the bytes, or null for a hash that is not accepted.</summary>
    public static byte[]? Digest(string hash, ReadOnlySpan<byte> bytes) =>
        Hashes.TryGetValue(hash, out var name) ? CryptographicOperations.HashData(name, bytes) : null;

    /// <summary>The FailureReason for the two algorithms of a signer, or null when they are accepted.</summary>
    public static string? Failure(CmsAlgorithm hash, CmsAlgorithm signature)
    {
        if (Weak.Contains(hash.Oid) || Weak.Contains(signature.Oid)) return "weak_algorithm";
        // SignedCms calls a signature with odd parameters a bad signature, which would hide the reason.
        var accepted = hash.HasNoParameters
            && signature.HasNoParameters
            && Hashes.TryGetValue(hash.Oid, out var name)
            && (signature.Oid == Rsa || (RsaWithHash.TryGetValue(signature.Oid, out var named) && named == name));
        return accepted ? null : "unsupported_algorithm";
    }

    public static bool KeyAccepted(X509Certificate2 certificate)
    {
        try
        {
            return certificate.PublicKey.Oid.Value == Rsa && Algorithms.KeyAllowed(certificate);
        }
        catch (Exception ex) when (IcpCertificate.IsMalformed(ex))
        {
            return false;
        }
    }

    /// <summary>RFC 6211: the attribute has the algorithms of the signer, and a signature one, never a MAC one.</summary>
    public static bool Protects(ReadOnlyMemory<byte> value, CmsAlgorithm hash, CmsAlgorithm signature)
    {
        var protection = new AsnReader(value, AsnEncodingRules.BER).ReadSequence();
        var sameHash = CmsAlgorithm.Read(protection).Same(hash);
        var sameSignature = CmsAlgorithm.Read(protection, new Asn1Tag(TagClass.ContextSpecific, 1)).Same(signature);
        protection.ThrowIfNotEmpty();
        return sameHash && sameSignature;
    }
}
