using System.Formats.Asn1;
using System.Globalization;
using System.Security.Cryptography;
using System.Security.Cryptography.Pkcs;
using System.Security.Cryptography.X509Certificates;
using System.Text;

namespace BrasilInterface.Crypto;

/// <summary>The checks of cmsSignature.inspect, on the thread that CmsSignature gives them.</summary>
internal sealed class CmsSignatureCheck
{
    private const string Data = "1.2.840.113549.1.7.1";
    private const string ContentType = "1.2.840.113549.1.9.3";
    private const string MessageDigest = "1.2.840.113549.1.9.4";
    private const string SigningTime = "1.2.840.113549.1.9.5";
    private const string Countersignature = "1.2.840.113549.1.9.6";
    private const string AlgorithmProtection = "1.2.840.113549.1.9.52";
    private const string SigningCertificateV2 = "1.2.840.113549.1.9.16.2.47";
    private const string SignaturePolicy = "1.2.840.113549.1.9.16.2.15";
    private const string Sha256 = "2.16.840.1.101.3.4.2.1";

    /// <summary>cmsSignature.R7: the limit of icpCertificate.R3 for all signers of a file, in equal parts.</summary>
    private const long MaxNameWork = 1_500_000_000;

    /// <summary>The signed attributes that the rules name. Any other one is told in NotChecked (cmsSignature.R8).</summary>
    private static readonly HashSet<string> KnownAttributes = new(StringComparer.Ordinal)
    {
        ContentType, MessageDigest, SigningTime, Countersignature, AlgorithmProtection, SigningCertificateV2, SignaturePolicy,
    };

    /// <summary>The extended key usages of the certificates of people: clientAuth and emailProtection (cmsSignature.R7).</summary>
    private static readonly HashSet<string> People = new(StringComparer.Ordinal) { "1.3.6.1.5.5.7.3.2", "1.3.6.1.5.5.7.3.4" };

    /// <summary>Of code, time stamps and OCSP. IcpCertificate refuses the ones of websites.</summary>
    private static readonly HashSet<string> NotPeople = new(StringComparer.Ordinal)
    {
        "1.3.6.1.5.5.7.3.3", "1.3.6.1.5.5.7.3.8", "1.3.6.1.5.5.7.3.9",
    };

    private readonly CmsSignatureFile _file;
    private readonly ContentInfo _content;
    private readonly CmsSignatureOptions _options;
    private readonly DateTimeOffset _now;
    private readonly Dictionary<string, byte[]> _digests = new(StringComparer.Ordinal);

    private CmsSignatureCheck(CmsSignatureFile file, ReadOnlyMemory<byte> content, CmsSignatureOptions options, DateTimeOffset now)
    {
        _file = file;
        _content = new ContentInfo(content.ToArray());
        _options = options;
        _now = now;
    }

    /// <summary>What the checks found. A failure without a claimed time came before the signature passed.</summary>
    private sealed record Outcome(
        string? FailureReason, string? CertificateFailure = null, IcpCertificateInfo? Certificate = null, string? ClaimedTime = null);

    public static CmsSignatureInfo Inspect(
        ReadOnlyMemory<byte> content, ReadOnlyMemory<byte> signature, CmsSignatureOptions options)
    {
        var now = CheckOptions(options);
        if (content.IsEmpty) throw BadInput("content must not be empty", "content");
        if (signature.Length > CmsSignature.MaxSignatureBytes)
        {
            throw BadInput("signature must have at most 1,048,576 bytes", "signature");
        }

        using var file = new CmsSignatureFile(signature);
        var check = new CmsSignatureCheck(file, content, options, now);
        var signers = file.Signers.Select(check.InspectSigner).ToArray();
        return new CmsSignatureInfo(
            signers.All(s => s.FailureReason is null) ? "signatures_ok_revocation_unchecked" : "failed", Utc(now), signers);
    }

    private static BrasilInterfaceCryptoException BadInput(string message, string field) =>
        new(CryptoErrorKind.InvalidInput, CmsSignature.Function, message, "cmsSignature.R1", field);

    private static BrasilInterfaceCryptoException BadOption(string field, string message, string rule) =>
        new(CryptoErrorKind.InvalidArgument, CmsSignature.Function, field + " " + message, rule, field);

    private static string Utc(DateTimeOffset time) =>
        time.UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture);

    /// <summary>Checks the options before the file is read, and returns the time to use, to the second.</summary>
    private static DateTimeOffset CheckOptions(CmsSignatureOptions options)
    {
        const string notPem = "must be PEM certificates";
        if (options.IntermediatesPem?.Contains(null!) == true) throw BadOption("intermediatesPem", notPem, "C-OPT-2");
        if (options.RootsPem?.Contains(null!) == true) throw BadOption("rootsPem", notPem, "C-OPT-2");
        // A blank form field must not mean today (cmsSignature.R7).
        if (options.Now is "") throw BadOption("now", "must be YYYY-MM-DD", "C-SIG-10");
        var now = IcpCertificate.ParseNow(options.Now, CmsSignature.Function);
        if (IcpCertificate.TooManyIntermediates(options.IntermediatesPem))
        {
            throw BadOption("intermediatesPem", "too long", "cmsSignature.R7");
        }
        foreach (var root in options.RootsPem ?? [])
        {
            try
            {
                IcpCertificate.ReadPem(root).Dispose();
            }
            catch (Exception ex) when (IcpCertificate.IsMalformed(ex))
            {
                throw BadOption("rootsPem", notPem, "C-OPT-2");
            }
        }
        return now.AddTicks(-(now.Ticks % TimeSpan.TicksPerSecond));
    }

    private CmsSignatureSigner InspectSigner(CmsFileSigner signer)
    {
        List<CmsAttribute> attributes = [];
        Outcome outcome;
        if (signer.SignedAttributes.Count == 0)
        {
            outcome = new Outcome("no_signed_attributes");
        }
        else
        {
            try
            {
                attributes = signer.SignedAttributes.Select(CmsSignatureFile.ReadAttribute).ToList();
                outcome = Check(signer, attributes);
            }
            catch (AsnContentException)
            {
                // The checks after the attributes handle what they expect, so this is one that cannot be read.
                outcome = new Outcome("malformed_signed_attributes");
            }
        }

        List<string> notChecked = ["revocation", "signing_time"];
        if (!attributes.Exists(a => a.Oid == SigningCertificateV2)) notChecked.Add("certificate_binding");
        if (attributes.Exists(a => a.Oid == SignaturePolicy)) notChecked.Add("signature_policy");
        if (attributes.Exists(a => !KnownAttributes.Contains(a.Oid))) notChecked.Add("other_signed_attributes");
        if (signer.HasUnsignedAttributes) notChecked.Add("unsigned_attributes");
        var ok = outcome.FailureReason is null;
        return new CmsSignatureSigner(
            ok ? "signature_ok_revocation_unchecked" : "failed",
            outcome.FailureReason,
            outcome.CertificateFailure,
            outcome.Certificate,
            outcome.ClaimedTime,
            ok ? CmsAlgorithms.HashName(signer.Hash.Oid) : null,
            notChecked);
    }

    /// <summary>The checks of cmsSignature.R5, in its order.</summary>
    private Outcome Check(CmsFileSigner signer, List<CmsAttribute> attributes)
    {
        var contentType = Single(attributes, ContentType)?.ReadObjectIdentifier();
        var messageDigest = Single(attributes, MessageDigest)?.ReadOctetString();
        var signingTime = Single(attributes, SigningTime);
        var claimedTime = signingTime is null ? null : ReadTime(signingTime);
        var binding = Single(attributes, SigningCertificateV2);
        var protection = Single(attributes, AlgorithmProtection)?.ReadEncodedValue();
        if (contentType != Data
            || messageDigest is null
            || attributes.Exists(a => a.Oid == Countersignature)
            || (protection is { } value && !CmsAlgorithms.Protects(value, signer.Hash, signer.SignatureAlgorithm)))
        {
            return new Outcome("malformed_signed_attributes");
        }
        if (CmsAlgorithms.Failure(signer.Hash, signer.SignatureAlgorithm) is { } failure) return new Outcome(failure);

        var named = _file.Named(signer);
        if (named.Count == 0) return new Outcome("signer_certificate_missing");
        if (named.Count > 1) return new Outcome("signer_certificate_ambiguous");
        // Chosen once: the key below, the binding, the chain and the result are all of this one (cmsSignature.R7).
        var certificate = named[0];
        if (!CmsAlgorithms.KeyAccepted(certificate)) return new Outcome("unsupported_algorithm");

        if (!ContentDigest(signer.Hash.Oid).AsSpan().SequenceEqual(messageDigest)) return new Outcome("content_mismatch");
        if (!CmsSignatureFile.SignatureMatches(signer, certificate, _content)) return new Outcome("signature_mismatch");
        if (binding is not null && BindingFailure(binding, certificate) is { } mismatch)
        {
            return new Outcome(mismatch, ClaimedTime: claimedTime);
        }

        var (certificateFailure, info) = InspectCertificate(certificate);
        return certificateFailure is null
            ? new Outcome(null, Certificate: info, ClaimedTime: claimedTime)
            : new Outcome("certificate_not_accepted", certificateFailure, ClaimedTime: claimedTime);
    }

    /// <summary>The hash of the content, made once for each algorithm.</summary>
    private byte[] ContentDigest(string hash)
    {
        if (!_digests.TryGetValue(hash, out var digest))
        {
            _digests[hash] = digest = CmsAlgorithms.Digest(hash, _content.Content)!;
        }
        return digest;
    }

    /// <summary>The value of an attribute, or null when it is not there. Throws when it comes twice or has not one value.</summary>
    private static AsnReader? Single(List<CmsAttribute> attributes, string oid)
    {
        var found = attributes.FindAll(a => a.Oid == oid);
        if (found.Count == 0) return null;
        if (found.Count > 1 || found[0].Values.Count != 1)
        {
            throw new AsnContentException("attribute must come once, with one value");
        }
        return new AsnReader(found[0].Values[0], AsnEncodingRules.BER);
    }

    /// <summary>RFC 5652 11.3: in UTC, with seconds and no fraction. A UTCTime is of 1950 to 2049.</summary>
    private static string ReadTime(AsnReader value)
    {
        var tag = value.PeekTag();
        var text = Encoding.ASCII.GetString(value.PeekContentBytes().Span);
        if (tag == Asn1Tag.UtcTime)
        {
            text = (string.CompareOrdinal(text, "5") >= 0 ? "19" : "20") + text;
        }
        else if (tag != Asn1Tag.GeneralizedTime)
        {
            throw new AsnContentException("signingTime is not a time");
        }
        return DateTimeOffset.TryParseExact(
                text, "yyyyMMddHHmmss'Z'", CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var time)
            ? Utc(time)
            : throw new AsnContentException("signingTime is not a time in UTC");
    }

    /// <summary>The first certificate of signingCertificateV2 is the one of the signer (cmsSignature.R6).</summary>
    private static string? BindingFailure(AsnReader binding, X509Certificate2 certificate)
    {
        try
        {
            var value = binding.ReadSequence();
            var ids = value.ReadSequence();
            var (hash, expected) = ReadCertificateId(ids);
            while (ids.HasData) ReadCertificateId(ids);
            if (value.HasData) value.ReadSequence(); // the policies
            value.ThrowIfNotEmpty();
            var digest = CmsAlgorithms.Digest(hash, certificate.RawDataMemory.Span);
            if (digest is null) return "unsupported_algorithm";
            if (digest.AsSpan().SequenceEqual(expected)) return null;
        }
        catch (AsnContentException)
        {
            // An attribute that cannot be read binds no certificate.
        }
        return "signer_certificate_mismatch";
    }

    /// <summary>RFC 5035 4: an ESSCertIDv2, whose hash is SHA-256 when it names none.</summary>
    private static (string Hash, byte[] Digest) ReadCertificateId(AsnReader ids)
    {
        var id = ids.ReadSequence();
        var hash = id.PeekTag().HasSameClassAndValue(Asn1Tag.Sequence) ? CmsAlgorithm.Read(id).Oid : Sha256;
        var digest = id.ReadOctetString();
        if (id.HasData) id.ReadSequence(); // the issuer and serial number
        id.ThrowIfNotEmpty();
        return (hash, digest);
    }

    private (string? Failure, IcpCertificateInfo? Info) InspectCertificate(X509Certificate2 certificate)
    {
        // The certificates of the file are only intermediates, never roots.
        List<string> intermediates = [.. _options.IntermediatesPem ?? []];
        intermediates.AddRange(_file.Certificates
            .Where(c => !c.RawDataMemory.Span.SequenceEqual(certificate.RawDataMemory.Span))
            .Select(ToPem));
        // The limit is for the options of the caller, checked before. Here the file went over it.
        if (IcpCertificate.TooManyIntermediates(intermediates)) return ("unknown_root", null);
        IcpCertificateInfo info;
        try
        {
            info = IcpCertificate.Inspect(
                ToPem(certificate),
                new IcpCertificateOptions
                {
                    IntermediatesPem = intermediates,
                    RootsPem = _options.RootsPem,
                    Purpose = CertificatePurpose.Signing,
                },
                _now,
                Math.Min(IcpCertificate.MaxNameWork, MaxNameWork / _file.Signers.Count));
        }
        catch (BrasilInterfaceCryptoException)
        {
            return ("invalid_chain", null);
        }
        if (!info.ChainValid) return (info.FailureReason, null);
        return IsOfAPerson(certificate) ? (null, info) : ("wrong_purpose", null);
    }

    /// <summary>Not of code, time stamps or OCSP, as far as the extension says. IcpCertificate read it before.</summary>
    private static bool IsOfAPerson(X509Certificate2 certificate)
    {
        var usages = certificate.Extensions.OfType<X509EnhancedKeyUsageExtension>()
            .SingleOrDefault()?.EnhancedKeyUsages.Cast<Oid>().Select(oid => oid.Value!).ToArray();
        return usages is null || (usages.Any(People.Contains) && !usages.Any(NotPeople.Contains));
    }

    /// <summary>With the line break at the end, which counts for the limit.</summary>
    private static string ToPem(X509Certificate2 certificate) => certificate.ExportCertificatePem() + "\n";
}
