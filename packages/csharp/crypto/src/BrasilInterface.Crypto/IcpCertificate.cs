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

/// <summary>What the certificate says, and if its chain passes. Nobody checked if it was revoked (cancelled).</summary>
/// <param name="FailureReason">
/// Null when the chain passes. <c>chain_too_complex</c> says that the certificates ask for more checking work than the limit
/// (icpCertificate.R3): the chain was not checked, so nothing was found out about the certificate. Try again with only the
/// intermediates of its chain, or check it with another tool.
/// </param>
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
    private const string OidServerAuth = "1.3.6.1.5.5.7.3.1";
    private const string OidClientAuth = "1.3.6.1.5.5.7.3.2";

    /// <summary>icpCertificate.R3: the most CA certificates allowed between the certificate and the root.</summary>
    private const int MaxChainCas = 3;

    /// <summary>icpCertificate.R1: the longest PEM text that is read.</summary>
    private const int MaxPemChars = 65_536;

    /// <summary>icpCertificate.R1: the most intermediates.</summary>
    private const int MaxIntermediates = 128;

    /// <summary>
    /// icpCertificate.R3: the most bytes of names times bytes of name constraints in one search. Over it, the reason is
    /// chain_too_complex.
    /// </summary>
    internal const long MaxNameWork = 300_000_000;

    private const string PemBegin = "-----BEGIN CERTIFICATE-----";
    private const string PemEnd = "-----END CERTIFICATE-----";
    private const string OidPolicyConstraints = "2.5.29.36";
    private const string OidNameConstraints = "2.5.29.30";

    /// <summary>icpCertificate.R1: the most characters all intermediates can have together.</summary>
    private const int MaxIntermediatesChars = 524_288;

    /// <summary>Reads a certificate and checks its chain offline; revocation is not checked.</summary>
    /// <remarks>On macOS a chain with an RSA-PSS signature is refused, as the system does not check it for .NET.
    /// On every system .NET also takes CAs from the certificate store of the machine: one there can make a good chain fail.</remarks>
    public static IcpCertificateInfo Inspect(string certPem, IcpCertificateOptions? options = null) =>
        Inspect(certPem, options, null);

    /// <summary>With an instant, the <c>Now</c> of the options is not read.</summary>
    internal static IcpCertificateInfo Inspect(
        string certPem, IcpCertificateOptions? options, DateTimeOffset? instant, long maxNameWork = MaxNameWork)
    {
        var purpose = options?.Purpose ?? CertificatePurpose.Any;
        if (!Enum.IsDefined(purpose))
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidArgument, "icpCertificate.inspect", "unsupported purpose", "icpCertificate.R5", "purpose");
        }

        DateTimeOffset now = instant ?? ParseNow(options?.Now, "icpCertificate.inspect");

        CheckTexts(options?.IntermediatesPem, "intermediatesPem");
        CheckTexts(options?.RootsPem, "rootsPem");
        if (TooManyIntermediates(options?.IntermediatesPem))
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidArgument, "icpCertificate.inspect", "IntermediatesPem too long", "icpCertificate.R1", "intermediatesPem");
        }

        X509Certificate2? cert = null;
        try
        {
            IcpCertificateInfo info;
            bool allowed;
            bool fits;
            try
            {
                cert = ReadPem(certPem ?? "");
                info = ReadInfo(cert);
                allowed = Allowed(cert);
                fits = MatchesPurpose(info.Purposes, purpose)
                    && (purpose != CertificatePurpose.Signing || !IsCaOrWebsite(cert));
            }
            catch (Exception ex) when (IsMalformed(ex))
            {
                throw new BrasilInterfaceCryptoException(
                    CryptoErrorKind.InvalidInput, "icpCertificate.inspect", "invalid PEM certificate", "icpCertificate.R1");
            }
            var failureReason = Precheck(cert, allowed, fits, now)
                ?? VerifyChain(cert, options?.IntermediatesPem, options?.RootsPem, now, maxNameWork);
            return failureReason is null
                ? info with { ChainValid = true, Status = "chain_ok_revocation_unchecked" }
                : info with { FailureReason = failureReason };
        }
        finally
        {
            cert?.Dispose();
        }
    }

    /// <summary>The first second of a day, or the present time without one.</summary>
    internal static DateTimeOffset ParseNow(string? text, string function)
    {
        if (text is null) return DateTimeOffset.UtcNow;
        if (!DateTimeOffset.TryParseExact(
                text, "yyyy-MM-dd", CultureInfo.InvariantCulture,
                DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var now))
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidArgument, function, "now must be YYYY-MM-DD", "C-SIG-10", "now");
        }
        return now;
    }

    /// <summary>The limits of icpCertificate.R1.</summary>
    internal static bool TooManyIntermediates(IReadOnlyCollection<string>? pems) =>
        pems?.Count > MaxIntermediates || pems?.Sum(pem => (long)pem.Length) > MaxIntermediatesChars;

    private static void CheckTexts(IReadOnlyList<string>? texts, string field)
    {
        if (texts?.Any(text => text is null) is true)
        {
            throw new BrasilInterfaceCryptoException(
                CryptoErrorKind.InvalidArgument, "icpCertificate.inspect", "null in a list of PEM texts", "C-OPT-2", field);
        }
    }

    /// <summary>What .NET throws for a malformed certificate, some of it only when a field is read.</summary>
    internal static bool IsMalformed(Exception ex) =>
        ex is CryptographicException or ArgumentException or AsnContentException or FormatException
            or InvalidOperationException or NotSupportedException or OverflowException;

    /// <summary>Reads every field that is returned. The result of the chain is filled in later.</summary>
    private static IcpCertificateInfo ReadInfo(X509Certificate2 cert)
    {
        if (cert.Extensions.DistinctBy(e => e.Oid?.Value).Count() != cert.Extensions.Count)
        {
            throw new CryptographicException("an extension twice");
        }
        var (kind, cpf, cnpj) = ExtractIcpHolder(cert);
        return new IcpCertificateInfo(
            Kind: kind,
            Cpf: cpf,
            Cnpj: cnpj,
            Subject: cert.Subject,
            Issuer: cert.Issuer,
            SerialNumber: cert.SerialNumber.ToUpperInvariant(),
            ValidFrom: cert.NotBefore.ToUniversalTime().ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
            ValidUntil: cert.NotAfter.ToUniversalTime().ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
            Purposes: ExtractPurposes(cert),
            ChainValid: false,
            Revocation: "not_checked",
            Status: "invalid",
            FailureReason: null
        );
    }

    private static bool Allowed(X509Certificate2 cert) =>
        Algorithms.SignatureAllowed(cert) && Algorithms.KeyAllowed(cert);

    private static string? Precheck(
        X509Certificate2 cert, bool allowed, bool fits, DateTimeOffset now)
    {
        if (!allowed) return "weak_algorithm";
        if (!fits) return "wrong_purpose";
        if (now.UtcDateTime < cert.NotBefore.ToUniversalTime()) return "not_yet_valid";
        if (now.UtcDateTime > cert.NotAfter.ToUniversalTime()) return "expired";
        return null;
    }

    /// <summary>Reads the first PEM block of a text.</summary>
    internal static X509Certificate2 ReadPem(string pem)
    {
        var start = pem.Length > MaxPemChars ? -1 : pem.IndexOf("-----BEGIN ", StringComparison.Ordinal);
        var end = start < 0 ? -1 : pem.IndexOf(PemEnd, start, StringComparison.Ordinal);
        if (end < 0 || string.CompareOrdinal(pem, start, PemBegin, 0, PemBegin.Length) != 0
            || pem.AsSpan(start, end - start).LastIndexOf("-----BEGIN ") != 0)
        {
            throw new CryptographicException("no PEM certificate");
        }
        var block = pem.AsSpan(start, end + PemEnd.Length - start);
        var der = Convert.FromBase64String(block[PemEncoding.Find(block).Base64Data].ToString());
        ExtensionCheck.Check(der);
        return X509CertificateLoader.LoadCertificate(der);
    }

    private static bool SameBytes(X509Certificate2 a, X509Certificate2 b) =>
        a.RawDataMemory.Span.SequenceEqual(b.RawDataMemory.Span);

    /// <summary>A CA that cannot be read, or with an algorithm outside the list of icpCertificate.R3, is left out.</summary>
    private static bool IsUsable(X509Certificate2 ca)
    {
        try
        {
            ReadInfo(ca);
            return Allowed(ca);
        }
        catch (Exception ex) when (IsMalformed(ex))
        {
            return false;
        }
    }

    /// <summary>The work that icpCertificate.R3 limits.</summary>
    private static long NameWork(X509Certificate2 cert, X509Certificate2[] cas)
    {
        static long Size(X509Certificate2 c, string oid) => c.Extensions[oid]?.RawData.Length ?? 0;
        return cas.Append(cert).Sum(c => c.SubjectName.RawData.Length + Size(c, OidSan))
            * cas.Sum(c => Size(c, OidNameConstraints));
    }

    /// <summary>The reason why the chain does not pass, or null.</summary>
    private static string? VerifyChain(
        X509Certificate2 cert, IReadOnlyList<string>? intermediatesPem, IReadOnlyList<string>? rootsPem, DateTimeOffset now,
        long maxNameWork)
    {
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
                ReadInfo(chain.ChainPolicy.CustomTrustStore[^1]);
            }
        }
        catch (Exception ex) when (IsMalformed(ex))
        {
            return "invalid_chain";
        }
        foreach (var pem in intermediatesPem ?? [])
        {
            var store = chain.ChainPolicy.ExtraStore;
            try
            {
                store.Add(ReadPem(pem));
            }
            catch (Exception ex) when (IsMalformed(ex))
            {
                continue;
            }
            if (!IsUsable(store[^1])) store.RemoveAt(store.Count - 1);
        }

        if (NameWork(cert, [.. chain.ChainPolicy.ExtraStore, .. chain.ChainPolicy.CustomTrustStore]) > maxNameWork)
        {
            return "chain_too_complex";
        }

        bool built;
        try
        {
            built = chain.Build(cert);
        }
        catch (CryptographicException)
        {
            // OpenSSL gives up on a list of many made-up CAs with a code .NET does not know.
            return "invalid_chain";
        }
        if (!built)
        {
            foreach (var st in chain.ChainStatus)
            {
                if (st.Status == X509ChainStatusFlags.NotTimeValid)
                {
                    return "expired";
                }
                if (st.Status is X509ChainStatusFlags.UntrustedRoot or X509ChainStatusFlags.PartialChain)
                {
                    return "unknown_root";
                }
            }
            return "invalid_chain";
        }

        if (chain.ChainElements.Count > MaxChainCas + 2) // the certificate, the CAs and the root
        {
            return "unknown_root";
        }
        // Both ends are compared byte by byte, whatever the library says.
        if (!SameBytes(chain.ChainElements[0].Certificate, cert)
            || !chain.ChainPolicy.CustomTrustStore.Any(root => SameBytes(root, chain.ChainElements[^1].Certificate)))
        {
            return "unknown_root";
        }
        // .NET also takes CAs from the stores of the system, which the filter before the search does not see.
        if (!chain.ChainElements.Skip(1).SkipLast(1).All(e => IsUsable(e.Certificate)))
        {
            return "weak_algorithm";
        }
        // The signature of the root is not checked.
        if (!Algorithms.KeyAllowed(chain.ChainElements[^1].Certificate))
        {
            return "weak_algorithm";
        }
        // Not every system holds a chain to the policyConstraints of a CA, so such a chain is refused.
        if (chain.ChainElements.SkipLast(1).Any(e => e.Certificate.Extensions[OidPolicyConstraints] is not null))
        {
            return "invalid_chain";
        }
        return null;
    }

    private static bool MatchesPurpose(IReadOnlyList<string> purposes, CertificatePurpose purpose) => purpose switch
    {
        CertificatePurpose.Signing => purposes.Contains("digitalSignature") || purposes.Contains("contentCommitment"),
        CertificatePurpose.ClientAuth => purposes.Contains("digitalSignature") && purposes.Contains("clientAuth"),
        _ => true,
    };

    /// <summary>The certificates that icpCertificate.R5 keeps out of signing.</summary>
    private static bool IsCaOrWebsite(X509Certificate2 cert) =>
        cert.Extensions.OfType<X509BasicConstraintsExtension>().Any(bc => bc.CertificateAuthority)
        || cert.Extensions.OfType<X509EnhancedKeyUsageExtension>()
            .Any(eku => eku.EnhancedKeyUsages.Cast<Oid>().Any(oid => oid.Value == OidServerAuth));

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
                return ("other", null, null); // what was read before the break does not count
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
