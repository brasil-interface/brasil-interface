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
            collection = X509CertificateLoader.LoadPkcs12Collection(
                input.Pfx.Span,
                pw,
                storageFlags);
        }
        catch (Exception)
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidInput, "cmsSign.sign", "failed to open PKCS#12 container", "cmsSign.R2", "pfx");
        }

        try
        {
            X509Certificate2? signerCert = null;
            foreach (var c in collection)
            {
                if (c.HasPrivateKey)
                {
                    signerCert = c;
                    break;
                }
            }
            if (signerCert is null)
            {
                throw new BrasilInterfaceCryptoException(
                    CryptoErrorKind.InvalidInput, "cmsSign.sign", "PKCS#12 missing private key", "cmsSign.R2", "pfx");
            }
            using (var rsa = signerCert.GetRSAPrivateKey())
            {
                if (rsa is null || rsa.KeySize < 2048)
                {
                    throw new BrasilInterfaceCryptoException(
                        CryptoErrorKind.InvalidInput, "cmsSign.sign", "signing key must be RSA >= 2048 bits", "cmsSign.R3", "pfx");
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
                    IncludeOption = X509IncludeOption.ExcludeRoot,
                };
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
