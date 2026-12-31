using System.Formats.Asn1;
using System.Globalization;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.RegularExpressions;

namespace BrasilInterface.Crypto;

public enum CryptoErrorKind
{
    InvalidInput,
    InvalidArgument,
}

public sealed class BrasilInterfaceCryptoException : Exception
{
    public CryptoErrorKind Kind { get; }
    public string Function { get; }
    public string Rule { get; }
    public string? Field { get; }

    public BrasilInterfaceCryptoException()
        : this(CryptoErrorKind.InvalidInput, "", "", "")
    {
    }

    public BrasilInterfaceCryptoException(string message)
        : this(CryptoErrorKind.InvalidInput, "", message, "")
    {
    }

    public BrasilInterfaceCryptoException(string message, Exception innerException)
        : base(message, innerException)
    {
        Kind = CryptoErrorKind.InvalidInput;
        Function = "";
        Rule = "";
    }

    public BrasilInterfaceCryptoException(CryptoErrorKind kind, string function, string message, string rule, string? field = null)
        : base(message)
    {
        Kind = kind;
        Function = function;
        Rule = rule;
        Field = field;
    }
}

public enum CertificatePurpose
{
    Any,
    Signing,
    ClientAuth,
}

public sealed record IcpCertificateOptions
{
    public IReadOnlyList<string>? IntermediatesPem { get; init; }
    public IReadOnlyList<string>? RootsPem { get; init; }
    public string? Now { get; init; }
    public CertificatePurpose Purpose { get; init; } = CertificatePurpose.Any;
}

public sealed record IcpCertificateInfo(
    string Kind,
    string? Cpf,
    string? Cnpj,
    string Subject,
    string Issuer,
    string SerialNumber,
    string ValidFrom,
    string ValidUntil,
    IReadOnlyList<string> Purposes,
    bool ChainValid,
    string Revocation,
    string Status,
    string? FailureReason
);

public static partial class IcpCertificate
{
    private const string OidSan = "2.5.29.17";
    private const string OidIcpCpf = "2.16.76.1.3.1";
    private const string OidIcpCnpj = "2.16.76.1.3.3";
    private const string OidIcpCpfResp = "2.16.76.1.3.4";
    private const string OidClientAuth = "1.3.6.1.5.5.7.3.2";

    /// <summary>icpCertificate.R3: the most CA certificates allowed between the certificate and the root.</summary>
    private const int MaxChainCas = 3;

    /// <summary>icpCertificate.R1: the longest PEM text that is read.</summary>
    private const int MaxPemChars = 65_536;

    /// <summary>icpCertificate.R1: the most characters all intermediates can have together.</summary>
    private const int MaxIntermediatesChars = 524_288;

    private static readonly HashSet<string> WeakSigOids = new(StringComparer.Ordinal)
    {
        "1.2.840.113549.1.1.2", // md2WithRSAEncryption
        "1.2.840.113549.1.1.4", // md5WithRSAEncryption
        "1.2.840.113549.1.1.5", // sha1WithRSAEncryption
        "1.2.840.10040.4.3",    // dsaWithSHA1
        "1.2.840.10045.4.1",    // ecdsaWithSHA1
    };

    public static IcpCertificateInfo Inspect(string certPem, IcpCertificateOptions? options = null)
    {
        var purpose = options?.Purpose ?? CertificatePurpose.Any;
        if (!Enum.IsDefined(purpose))
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidArgument, "icpCertificate.inspect", "unsupported purpose", "icpCertificate.R5", "purpose");
        }

        DateTimeOffset now = DateTimeOffset.UtcNow;
        if (!string.IsNullOrEmpty(options?.Now))
        {
            if (!DateTimeOffset.TryParseExact(
                    options.Now, "yyyy-MM-dd", CultureInfo.InvariantCulture,
                    DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out now))
            {
                throw new BrasilInterfaceCryptoException(
                    CryptoErrorKind.InvalidArgument, "icpCertificate.inspect", "now must be YYYY-MM-DD", "C-SIG-10", "now");
            }
        }

        if (options?.IntermediatesPem?.Sum(pem => (long)pem.Length) > MaxIntermediatesChars)
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidArgument, "icpCertificate.inspect", "IntermediatesPem too long", "icpCertificate.R1", "intermediatesPem");
        }

        X509Certificate2 cert;
        try
        {
            if (string.IsNullOrWhiteSpace(certPem) || !certPem.Contains("BEGIN CERTIFICATE", StringComparison.Ordinal))
            {
                throw new CryptographicException("not PEM");
            }
            cert = ReadPem(certPem);
        }
        catch (Exception ex) when (ex is CryptographicException or ArgumentException)
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidInput, "icpCertificate.inspect", "invalid PEM certificate", "icpCertificate.R1");
        }

        using (cert)
        {
            var (kind, cpf, cnpj) = ExtractIcpHolder(cert);
            var purposes = ExtractPurposes(cert);
            var (chainValid, failureReason) = VerifyChain(cert, options?.IntermediatesPem, options?.RootsPem, now, purpose);
            return new IcpCertificateInfo(
                Kind: kind,
                Cpf: cpf,
                Cnpj: cnpj,
                Subject: cert.Subject,
                Issuer: cert.Issuer,
                SerialNumber: cert.SerialNumber.ToUpperInvariant(),
                ValidFrom: cert.NotBefore.ToUniversalTime().ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
                ValidUntil: cert.NotAfter.ToUniversalTime().ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
                Purposes: purposes,
                ChainValid: chainValid,
                Revocation: "not_checked",
                Status: chainValid ? "chain_ok_revocation_unchecked" : "invalid",
                FailureReason: failureReason
            );
        }
    }

    private static X509Certificate2 ReadPem(string pem)
    {
        if (pem.Length > MaxPemChars)
        {
            throw new CryptographicException("PEM text too long");
        }
        return X509Certificate2.CreateFromPem(pem);
    }

    private static bool SameBytes(X509Certificate2 a, X509Certificate2 b) =>
        a.RawDataMemory.Span.SequenceEqual(b.RawDataMemory.Span);

    private static (bool Valid, string? Reason) VerifyChain(
        X509Certificate2 cert,
        IReadOnlyList<string>? intermediatesPem,
        IReadOnlyList<string>? rootsPem,
        DateTimeOffset now,
        CertificatePurpose purpose)
    {
        if (WeakSigOids.Contains(cert.SignatureAlgorithm.Value ?? ""))
        {
            return (false, "weak_algorithm");
        }
        using (var rsa = cert.GetRSAPublicKey())
        {
            if (rsa is not null && rsa.KeySize < 2048)
            {
                return (false, "weak_algorithm");
            }
        }
        if (!MatchesPurpose(cert, purpose))
        {
            return (false, "wrong_purpose");
        }
        if (now.UtcDateTime < cert.NotBefore.ToUniversalTime())
        {
            return (false, "not_yet_valid");
        }
        if (now.UtcDateTime > cert.NotAfter.ToUniversalTime())
        {
            return (false, "expired");
        }

        using var chain = new X509Chain();
        chain.ChainPolicy.RevocationMode = X509RevocationMode.NoCheck;
        chain.ChainPolicy.DisableCertificateDownloads = true;
        chain.ChainPolicy.TrustMode = X509ChainTrustMode.CustomRootTrust;
        chain.ChainPolicy.VerificationTime = now.UtcDateTime;
        chain.ChainPolicy.VerificationFlags = X509VerificationFlags.NoFlag;

        var roots = rootsPem is { Count: > 0 } ? rootsPem : IcpRoots.DefaultPem;
        try
        {
            foreach (var r in roots)
            {
                chain.ChainPolicy.CustomTrustStore.Add(ReadPem(r));
            }
            if (intermediatesPem is not null)
            {
                foreach (var im in intermediatesPem)
                {
                    try
                    {
                        chain.ChainPolicy.ExtraStore.Add(ReadPem(im));
                    }
                    catch (CryptographicException)
                    {
                        // Ignore unreadable extra intermediates
                    }
                }
            }
        }
        catch (CryptographicException)
        {
            return (false, "invalid_chain");
        }

        bool built;
        try
        {
            built = chain.Build(cert);
        }
        catch (CryptographicException)
        {
            // OpenSSL gives up on a list of many made-up CAs with a code .NET does not know.
            return (false, "invalid_chain");
        }
        if (!built)
        {
            foreach (var st in chain.ChainStatus)
            {
                if (st.Status == X509ChainStatusFlags.NotTimeValid)
                {
                    return (false, "expired");
                }
                if (st.Status is X509ChainStatusFlags.UntrustedRoot or X509ChainStatusFlags.PartialChain)
                {
                    return (false, "unknown_root");
                }
            }
            return (false, "invalid_chain");
        }

        if (chain.ChainElements.Count > MaxChainCas + 2) // the certificate, the CAs and the root
        {
            return (false, "unknown_root");
        }
        // Both ends are compared byte by byte, whatever the library says.
        if (!SameBytes(chain.ChainElements[0].Certificate, cert)
            || !chain.ChainPolicy.CustomTrustStore.Any(root => SameBytes(root, chain.ChainElements[^1].Certificate)))
        {
            return (false, "unknown_root");
        }
        for (int i = 0; i < chain.ChainElements.Count; i++)
        {
            var c = chain.ChainElements[i].Certificate;
            bool isRoot = i == chain.ChainElements.Count - 1;
            if (!isRoot && WeakSigOids.Contains(c.SignatureAlgorithm.Value ?? ""))
            {
                return (false, "weak_algorithm");
            }
            using var rsa = c.GetRSAPublicKey();
            if (rsa is not null && rsa.KeySize < 2048)
            {
                return (false, "weak_algorithm");
            }
        }
        return (true, null);
    }

    private static bool MatchesPurpose(X509Certificate2 cert, CertificatePurpose purpose)
    {
        if (purpose == CertificatePurpose.Any) return true;
        var ku = cert.Extensions.OfType<X509KeyUsageExtension>().FirstOrDefault()?.KeyUsages ?? X509KeyUsageFlags.None;
        if (purpose == CertificatePurpose.Signing)
        {
            return (ku & (X509KeyUsageFlags.DigitalSignature | X509KeyUsageFlags.NonRepudiation)) != 0;
        }
        if (purpose == CertificatePurpose.ClientAuth)
        {
            if ((ku & X509KeyUsageFlags.DigitalSignature) == 0) return false;
            var eku = cert.Extensions.OfType<X509EnhancedKeyUsageExtension>().FirstOrDefault();
            if (eku is null) return false;
            foreach (var oid in eku.EnhancedKeyUsages)
            {
                if (oid.Value == OidClientAuth) return true;
            }
            return false;
        }
        return false;
    }

    private static List<string> ExtractPurposes(X509Certificate2 cert)
    {
        var list = new List<string>();
        var ku = cert.Extensions.OfType<X509KeyUsageExtension>().FirstOrDefault()?.KeyUsages ?? X509KeyUsageFlags.None;
        if ((ku & X509KeyUsageFlags.DigitalSignature) != 0) list.Add("digitalSignature");
        if ((ku & X509KeyUsageFlags.NonRepudiation) != 0) list.Add("contentCommitment");
        var eku = cert.Extensions.OfType<X509EnhancedKeyUsageExtension>().FirstOrDefault();
        if (eku is not null)
        {
            foreach (var oid in eku.EnhancedKeyUsages)
            {
                if (oid.Value == OidClientAuth) list.Add("clientAuth");
            }
        }
        return list;
    }

    private static (string Kind, string? Cpf, string? Cnpj) ExtractIcpHolder(X509Certificate2 cert)
    {
        string? cpf = null;
        string? cpfResp = null;
        string? cnpj = null;
        var san = cert.Extensions[OidSan];
        if (san is not null)
        {
            try
            {
                var reader = new AsnReader(san.RawData, AsnEncodingRules.DER);
                var seq = reader.ReadSequence();
                while (seq.HasData)
                {
                    var tag = seq.PeekTag();
                    if (tag.TagClass == TagClass.ContextSpecific && tag.TagValue == 0)
                    {
                        var (oid, text) = ReadOtherName(seq.ReadSequence(tag));
                        if (oid == OidIcpCpf && CpfValue().Match(text) is { Success: true } holder)
                        {
                            cpf = holder.Groups[1].Value;
                        }
                        else if (oid == OidIcpCpfResp && CpfValue().Match(text) is { Success: true } responsible)
                        {
                            cpfResp = responsible.Groups[1].Value;
                        }
                        else if (oid == OidIcpCnpj && CnpjValue().Match(text) is { Success: true } company)
                        {
                            cnpj = company.Groups[1].Value.ToUpperInvariant();
                        }
                    }
                    else
                    {
                        seq.ReadEncodedValue();
                    }
                }
            }
            catch (AsnContentException)
            {
                // Ignore malformed SAN
            }
        }
        cpf ??= cpfResp;
        if (cnpj is not null) return ("eCNPJ", cpf, cnpj);
        if (cpf is not null) return ("eCPF", cpf, null);
        return ("other", null, null);
    }

    /// <summary>The OID and the value as Latin-1 text, which is "" for a type icpCertificate.R2 does not allow.</summary>
    private static (string Oid, string Text) ReadOtherName(AsnReader otherName)
    {
        try
        {
            var oid = otherName.ReadObjectIdentifier();
            var value = otherName.ReadSequence(new Asn1Tag(TagClass.ContextSpecific, 0, true));
            var tag = value.PeekTag();
            ReadOnlyMemory<byte> content = default;
            _ = tag.TagClass == TagClass.Universal && !tag.IsConstructed && (UniversalTagNumber)tag.TagValue switch
            {
                UniversalTagNumber.OctetString => value.TryReadPrimitiveOctetString(out content),
                UniversalTagNumber.UTF8String or UniversalTagNumber.PrintableString or UniversalTagNumber.IA5String =>
                    value.TryReadPrimitiveCharacterStringBytes(tag, out content),
                _ => false,
            };
            return (oid, Encoding.Latin1.GetString(content.Span));
        }
        catch (AsnContentException)
        {
            return ("", ""); // a malformed otherName does not hide the others
        }
    }

    /// <summary>
    /// Only spaces are dropped around a value, and the eight characters before the CPF are printable ASCII, so another
    /// character in front never shifts the digits.
    /// </summary>
    [GeneratedRegex(@"\A *[\x21-\x7e][\x20-\x7e]{7}([0-9]{11})", RegexOptions.CultureInvariant)]
    private static partial Regex CpfValue();

    [GeneratedRegex(@"\A *([0-9A-Za-z]{12}[0-9]{2}) *\z", RegexOptions.CultureInvariant)]
    private static partial Regex CnpjValue();
}
