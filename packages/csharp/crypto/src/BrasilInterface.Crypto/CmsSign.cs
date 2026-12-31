using System.Formats.Asn1;
using System.Security.Cryptography;
using System.Security.Cryptography.Pkcs;
using System.Security.Cryptography.X509Certificates;
using System.Text;

namespace BrasilInterface.Crypto;

public sealed record CmsSignInput(
    ReadOnlyMemory<byte> Content,
    ReadOnlyMemory<byte> Pfx,
    string Password,
    string HashAlgorithm = "SHA-256")
{
    public override string ToString() =>
        $"CmsSignInput {{ Content = <{Content.Length} bytes>, Pfx = <redacted>, Password = <redacted>, HashAlgorithm = {HashAlgorithm} }}";
}

public sealed record CmsSignature(
    ReadOnlyMemory<byte> Signature,
    string Format,
    string HashAlgorithm,
    string SignerSubject,
    string SignerSerialNumber);

public static class CmsSign
{
    public const int MaxPfxBytes = 262_144;
    public const int MaxPasswordBytes = 1_024;

    private static readonly Dictionary<string, Oid> HashOids = new(StringComparer.Ordinal)
    {
        ["SHA-256"] = new Oid("2.16.840.1.101.3.4.2.1"),
        ["SHA-384"] = new Oid("2.16.840.1.101.3.4.2.2"),
        ["SHA-512"] = new Oid("2.16.840.1.101.3.4.2.3"),
    };

    /// <summary>The iteration caps of cmsSign.R2; the rest are the loader's defaults.</summary>
    private static readonly Pkcs12LoaderLimits Limits = new()
    {
        MacIterationLimit = 600_000,
        IndividualKdfIterationLimit = 600_000,
        TotalKdfIterationLimit = 2_000_000,
    };

    /// <summary>Refuses a file with no MAC made from the password.</summary>
    private static void CheckMac(ReadOnlyMemory<byte> pfx)
    {
        if (Pkcs12Info.Decode(pfx, out _, skipCopy: true).IntegrityMode != Pkcs12IntegrityMode.Password)
        {
            throw new CryptographicException("no MAC");
        }
    }

    /// <summary>The private keys of a file the loader took: the loader drops a key that has no certificate.</summary>
    private static int CountKeys(ReadOnlyMemory<byte> pfx, string password)
    {
        int keys = 0;
        foreach (Pkcs12SafeContents contents in Pkcs12Info.Decode(pfx, out _, skipCopy: true).AuthenticatedSafe)
        {
            if (contents.ConfidentialityMode == Pkcs12ConfidentialityMode.Password)
            {
                contents.Decrypt(password);
            }
            foreach (Pkcs12SafeBag bag in contents.GetBags())
            {
                if (bag is Pkcs12SafeContentsBag)
                {
                    throw new CryptographicException("nested safe contents");
                }
                keys += bag is Pkcs12KeyBag or Pkcs12ShroudedKeyBag ? 1 : 0;
            }
        }
        return keys;
    }

    public static CmsSignature Sign(CmsSignInput input)
    {
        if (input is null || input.Content.IsEmpty)
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidInput, "cmsSign.sign", "content must not be empty", "cmsSign.R1", "content");
        }
        if (input.Pfx.IsEmpty)
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidInput, "cmsSign.sign", "pfx must not be empty", "cmsSign.R1", "pfx");
        }
        if (input.Pfx.Length > MaxPfxBytes)
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidInput, "cmsSign.sign", "pfx exceeds maximum size", "cmsSign.R1", "pfx");
        }
        var pw = input.Password ?? "";
        if (Encoding.UTF8.GetByteCount(pw) > MaxPasswordBytes)
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidArgument, "cmsSign.sign", "password exceeds maximum size", "cmsSign.R1", "password");
        }
        var hashAlg = string.IsNullOrEmpty(input.HashAlgorithm) ? "SHA-256" : input.HashAlgorithm;
        if (!HashOids.TryGetValue(hashAlg, out var digestOid))
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidArgument, "cmsSign.sign", "unsupported hash algorithm", "cmsSign.R4", "hash_algorithm");
        }

        X509Certificate2Collection collection;
        try
        {
            // EphemeralKeySet is not supported on macOS Keychain; fall back to DefaultKeySet on macOS.
            var storageFlags = OperatingSystem.IsMacOS()
                ? X509KeyStorageFlags.DefaultKeySet
                : X509KeyStorageFlags.EphemeralKeySet;
            CheckMac(input.Pfx);
            collection = X509CertificateLoader.LoadPkcs12Collection(
                input.Pfx.Span,
                pw,
                storageFlags,
                Limits);
            if (CountKeys(input.Pfx, pw) != 1)
            {
                throw new CryptographicException("not one private key");
            }
        }
        catch (Exception)
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidInput, "cmsSign.sign", "failed to open PKCS#12 container", "cmsSign.R2", "pfx");
        }

        try
        {
            var withKey = collection.Where(c => c.HasPrivateKey).Take(2).ToArray();
            if (withKey.Length != 1)
            {
                throw new BrasilInterfaceCryptoException(
                    CryptoErrorKind.InvalidInput, "cmsSign.sign", "PKCS#12 must have one private key with its certificate", "cmsSign.R2", "pfx");
            }
            var signerCert = withKey[0];
            using (var rsa = signerCert.GetRSAPrivateKey())
            {
                if (rsa is null || rsa.KeySize < 2048)
                {
                    throw new BrasilInterfaceCryptoException(
                        CryptoErrorKind.InvalidInput, "cmsSign.sign", "signing key must be RSA >= 2048 bits", "cmsSign.R3", "pfx");
                }
                // The loader pairs them by the ids in the file, which can lie.
                if (!rsa.ExportSubjectPublicKeyInfo().AsSpan().SequenceEqual(signerCert.PublicKey.ExportSubjectPublicKeyInfo()))
                {
                    throw new BrasilInterfaceCryptoException(
                        CryptoErrorKind.InvalidInput, "cmsSign.sign", "PKCS#12 has no certificate for its private key", "cmsSign.R2", "pfx");
                }
            }

            byte[] der;
            try
            {
                var contentInfo = new ContentInfo(input.Content.ToArray());
                var signedCms = new SignedCms(contentInfo, detached: true);
                var cmsSigner = new CmsSigner(SubjectIdentifierType.IssuerAndSerialNumber, signerCert)
                {
                    DigestAlgorithm = digestOid,
                    // Any other option builds a chain, which can fetch an address named in the certificate.
                    IncludeOption = X509IncludeOption.EndCertOnly,
                };
                // With no attribute .NET signs the bare content, and that signature also fits another document.
                cmsSigner.SignedAttributes.Add(new Pkcs9SigningTime());
                foreach (var c in collection)
                {
                    if (!c.Equals(signerCert))
                    {
                        cmsSigner.Certificates.Add(c);
                    }
                }
                signedCms.ComputeSignature(cmsSigner);
                der = signedCms.Encode();
            }
            catch (Exception)
            {
                throw new BrasilInterfaceCryptoException(
                    CryptoErrorKind.InvalidInput, "cmsSign.sign", "failed to sign CMS payload", "cmsSign.R5", "pfx");
            }

            string subject;
            try
            {
                subject = SubjectNameFormatter.Format(signerCert.SubjectName);
            }
            catch (AsnContentException)
            {
                throw new BrasilInterfaceCryptoException(
                    CryptoErrorKind.InvalidInput, "cmsSign.sign", "certificate subject is malformed", "cmsSign.R5", "pfx");
            }

            var serial = Convert.ToHexStringLower(signerCert.SerialNumberBytes.Span).TrimStart('0');
            if (string.IsNullOrEmpty(serial)) serial = "0";

            return new CmsSignature(
                der,
                "cms_detached_der",
                hashAlg,
                subject,
                serial);
        }
        finally
        {
            foreach (var c in collection)
            {
                c.Dispose();
            }
        }
    }
}
