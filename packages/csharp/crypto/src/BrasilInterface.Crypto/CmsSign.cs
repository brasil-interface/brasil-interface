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

public sealed record CmsSignResult(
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

    private const string EncryptedData = "1.2.840.113549.1.7.6";
    private const string Pbes2 = "1.2.840.113549.1.5.13";
    private const int MaxKdfIterations = 600_000;
    private const int MaxTotalKdfIterations = 2_000_000;

    /// <summary>The iteration caps of cmsSign.R2; the rest are the loader's defaults. The loader leaves the MAC out of the total.</summary>
    private static Pkcs12LoaderLimits LimitsOf(ReadOnlyMemory<byte> pfx)
    {
        int mac = MacIterations(pfx);
        if (mac is < 1 or > MaxKdfIterations)
        {
            throw new CryptographicException("too many iterations");
        }
        return new Pkcs12LoaderLimits
        {
            MacIterationLimit = MaxKdfIterations,
            IndividualKdfIterationLimit = MaxKdfIterations,
            TotalKdfIterationLimit = MaxTotalKdfIterations - mac,
        };
    }

    /// <summary>The MAC's iteration count, which .NET does not show (RFC 7292, section 4).</summary>
    private static int MacIterations(ReadOnlyMemory<byte> pfx)
    {
        AsnReader file = new AsnReader(pfx, AsnEncodingRules.BER).ReadSequence();
        file.ReadEncodedValue(); // version
        file.ReadEncodedValue(); // authSafe
        AsnReader mac = file.ReadSequence();
        mac.ReadEncodedValue(); // digest
        mac.ReadEncodedValue(); // salt
        return !mac.HasData ? 1 : mac.TryReadInt32(out int count) ? count : int.MaxValue;
    }

    /// <summary>Refuses a file with no MAC made from the password, or with data after it.</summary>
    private static void CheckMac(ReadOnlyMemory<byte> pfx)
    {
        if (Pkcs12Info.Decode(pfx, out int read, skipCopy: true).IntegrityMode != Pkcs12IntegrityMode.Password || read != pfx.Length)
        {
            throw new CryptographicException("no MAC, or data after the file");
        }
    }

    /// <summary>Refuses a file with a part encrypted with too many iterations, which .NET does not show before it decrypts.</summary>
    private static void CheckPartIterations(ReadOnlyMemory<byte> pfx)
    {
        var tag0 = new Asn1Tag(TagClass.ContextSpecific, 0);
        AsnReader file = new AsnReader(pfx, AsnEncodingRules.BER).ReadSequence();
        file.ReadEncodedValue(); // version
        AsnReader authSafe = file.ReadSequence();
        authSafe.ReadEncodedValue(); // the type
        AsnReader parts = new AsnReader(authSafe.ReadSequence(tag0).ReadOctetString(), AsnEncodingRules.BER).ReadSequence();
        long total = MacIterations(pfx);
        while (parts.HasData)
        {
            AsnReader part = parts.ReadSequence();
            if (part.ReadObjectIdentifier() != EncryptedData) continue;
            AsnReader encrypted = part.ReadSequence(tag0).ReadSequence();
            encrypted.ReadEncodedValue(); // version
            AsnReader content = encrypted.ReadSequence();
            content.ReadEncodedValue(); // the type
            AsnReader algorithm = content.ReadSequence();
            bool pbes2 = algorithm.ReadObjectIdentifier() == Pbes2;
            AsnReader parameters = algorithm.ReadSequence();
            if (pbes2)
            {
                parameters = parameters.ReadSequence();
                parameters.ReadEncodedValue(); // PBKDF2, or the loader refuses it
                parameters = parameters.ReadSequence();
            }
            parameters.ReadEncodedValue(); // salt
            if (!parameters.TryReadInt32(out int count) || count is < 1 or > MaxKdfIterations || (total += count) > MaxTotalKdfIterations)
            {
                throw new CryptographicException("too many iterations");
            }
        }
    }

    /// <summary>
    /// The private keys of the file: the loader drops a key that has no certificate. Checks each certificate too, before
    /// the loader reads it. Nothing is decrypted before the MAC is checked: the time would tell which part was damaged.
    /// </summary>
    private static int CountKeys(ReadOnlyMemory<byte> pfx, string password)
    {
        int keys = 0;
        var file = Pkcs12Info.Decode(pfx, out _, skipCopy: true);
        if (!file.VerifyMac(password)) throw new CryptographicException("wrong password");
        foreach (Pkcs12SafeContents contents in file.AuthenticatedSafe)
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
                if (bag is Pkcs12CertBag { IsX509Certificate: true } certificate)
                {
                    ExtensionCheck.Check(new AsnReader(certificate.EncodedCertificate, AsnEncodingRules.BER).ReadOctetString());
                }
                keys += bag is Pkcs12KeyBag or Pkcs12ShroudedKeyBag ? 1 : 0;
            }
        }
        return keys;
    }

    /// <summary>Signs the content with an A1 .pfx and returns a detached CMS signature in DER.</summary>
    /// <remarks>
    /// It signs with an expired certificate too, and does not check revocation (cmsSign.R6). Check the
    /// certificate first with <see cref="IcpCertificate.Inspect"/>. It takes the certificate as PEM:
    /// <c>openssl pkcs12 -in a1.pfx -clcerts -nokeys -out cert.pem</c>
    /// </remarks>
    /// <example><code>
    /// var info = IcpCertificate.Inspect(certPem, new() { IntermediatesPem = chain, Purpose = CertificatePurpose.Signing });
    /// if (!info.ChainValid) throw new InvalidOperationException(info.FailureReason); // such as "expired"
    /// var signed = CmsSign.Sign(new CmsSignInput(content, pfx, password));
    /// </code></example>
    public static CmsSignResult Sign(CmsSignInput input)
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
        if (pw.Contains('\0', StringComparison.Ordinal))
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidArgument, "cmsSign.sign", "password must not have a NUL character", "cmsSign.R1", "password");
        }
        var hashAlg = input.HashAlgorithm ?? "SHA-256";
        if (!HashOids.TryGetValue(hashAlg, out var digestOid))
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidArgument, "cmsSign.sign", "unsupported hash algorithm", "cmsSign.R4", "hashAlgorithm");
        }

        X509Certificate2Collection collection;
        try
        {
            // EphemeralKeySet is not supported on macOS Keychain; fall back to DefaultKeySet on macOS.
            var storageFlags = OperatingSystem.IsMacOS()
                ? X509KeyStorageFlags.DefaultKeySet
                : X509KeyStorageFlags.EphemeralKeySet;
            CheckMac(input.Pfx);
            var limits = LimitsOf(input.Pfx);
            CheckPartIterations(input.Pfx);
            if (CountKeys(input.Pfx, pw) != 1)
            {
                throw new CryptographicException("not one private key");
            }
            collection = X509CertificateLoader.LoadPkcs12Collection(
                input.Pfx.Span,
                pw,
                storageFlags,
                limits);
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

            return new CmsSignResult(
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
