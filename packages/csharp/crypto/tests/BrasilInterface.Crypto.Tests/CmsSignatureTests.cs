using System.Formats.Asn1;
using System.Globalization;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using Xunit;
using static BrasilInterface.Crypto.Tests.CmsFileBuilder;
using Shared = BrasilInterface.Crypto.Tests.CmsSignatureSharedCasesTests;

namespace BrasilInterface.Crypto.Tests;

public sealed class CmsSignatureTests
{
    private const string Passed = "signatures_ok_revocation_unchecked";
    private const string TimeStamp = "1.2.840.113549.1.9.16.2.14";

    private static void AssertRefuses(CryptoErrorKind kind, string rule, string field, Action call)
    {
        var ex = Assert.Throws<BrasilInterfaceCryptoException>(call);
        Assert.Equal(kind, ex.Kind);
        Assert.Equal(rule, ex.Rule);
        Assert.Equal(field, ex.Field);
        Assert.Equal("cmsSignature.inspect", ex.Function);
    }

    private static void AssertInvalidFile(Action call, string rule = "cmsSignature.R1") =>
        AssertRefuses(CryptoErrorKind.InvalidInput, rule, "signature", call);

    private static CmsSignatureSigner AssertFails(string reason, CmsSignatureInfo info)
    {
        Assert.Equal("failed", info.Status);
        var signer = Assert.Single(info.Signers);
        Assert.Equal(reason, signer.FailureReason);
        Assert.Null(signer.Certificate);
        Assert.Null(signer.HashAlgorithm);
        return signer;
    }

    [Theory]
    [InlineData("SHA-256")]
    [InlineData("SHA-384")]
    [InlineData("SHA-512")]
    public void AnOutputOfCmsSignPasses(string hash)
    {
        using var withKey = Person.CopyWithPrivateKey(Key);
        var pfx = withKey.Export(X509ContentType.Pkcs12, "test-only-pass")!;
        var signature = CmsSign.Sign(new CmsSignInput(Document, pfx, "test-only-pass", hash)).Signature;
        var info = CmsSignature.Inspect(Document, signature, Options);
        Assert.Equal(Passed, info.Status);
        Assert.Equal(hash, info.Signers[0].HashAlgorithm);
        Assert.Equal("CN=TEST-ONLY PERSON", info.Signers[0].Certificate!.Subject);
        // Without a Now, the present time is the one that was used.
        Assert.Equal(20, info.CheckedAt.Length);
        var age = DateTimeOffset.UtcNow - DateTimeOffset.Parse(info.CheckedAt, CultureInfo.InvariantCulture);
        Assert.InRange(age, TimeSpan.Zero, TimeSpan.FromMinutes(5));

        // Without options the roots are those of ICP-Brasil.
        var signer = AssertFails("certificate_not_accepted", CmsSignature.Inspect(Document, signature));
        Assert.Equal("unknown_root", signer.CertificateFailure);
    }

    [Fact]
    public void TakesOneMebibyteAndNoMore()
    {
        byte[] WithPadding(int size) =>
            new CmsFileBuilder { Unsigned = [Attribute(TimeStamp, Encode(w => w.WriteOctetString(new byte[size])))] }.Build();
        var padding = 2_000_000 - WithPadding(1_000_000).Length + (1_048_576 - 1_000_000);
        var largest = WithPadding(padding);
        Assert.Equal(1_048_576, largest.Length);
        Assert.Equal(Passed, CmsSignature.Inspect(Document, largest, Options).Status);
        AssertInvalidFile(() => CmsSignature.Inspect(Document, WithPadding(padding + 1), Options));
    }

    [Fact]
    public void TakesSixtyFourCertificatesAndNoMore()
    {
        CmsFileBuilder With(int count) => new() { Certificates = [.. Enumerable.Repeat(Root.RawData, count - 1), Person.RawData] };
        Assert.Equal(Passed, With(64).Inspect().Status);
        AssertInvalidFile(() => With(65).Inspect(), "cmsSignature.R2");
    }

    /// <summary>The limit is on the options, and a file that goes over it never raises it (cmsSignature.R7).</summary>
    [Fact]
    public void TakesAsManyIntermediateCharactersAsAllowed()
    {
        var most = Options with { IntermediatesPem = [new string('x', 524_288)] };
        AssertRefuses(CryptoErrorKind.InvalidArgument, "cmsSignature.R7", "intermediatesPem",
            () => CmsSignature.Inspect(null, null, Options with { IntermediatesPem = [new string('x', 524_289)] }));
        // The certificate of the signer is not an intermediate, so a file with no other one adds nothing.
        Assert.Equal(Passed, CmsSignature.Inspect(Document, new CmsFileBuilder().Build(), most).Status);
        var two = new CmsFileBuilder { Certificates = [Person.RawData, Root.RawData] }.Build();
        var signer = AssertFails("certificate_not_accepted", CmsSignature.Inspect(Document, two, most));
        Assert.Equal("unknown_root", signer.CertificateFailure);
        // The other certificate counts as a PEM file with a line break at its end, as in the other languages.
        var left = 524_288 - Root.ExportCertificatePem().Length - 1;
        CmsSignatureInfo With(int size) => CmsSignature.Inspect(Document, two, Options with { IntermediatesPem = [new string('x', size)] });
        Assert.Equal(Passed, With(left).Status);
        AssertFails("certificate_not_accepted", With(left + 1));
    }

    [Theory]
    [InlineData("SignerInfo")]
    [InlineData("SignedData")]
    [InlineData("content")]
    [InlineData("ContentInfo")]
    [InlineData("file")]
    public void RefusesMoreDataAfterAStructure(string place) =>
        AssertInvalidFile(() => new CmsFileBuilder { ExtraIn = place }.Inspect());

    [Fact]
    public void RefusesMoreDataAfterTheParameters() =>
        AssertInvalidFile(() => new CmsFileBuilder { Parameters = [5, 0, 5, 0] }.Inspect());

    [Fact]
    public void RefusesACertificateThatIsNotDer()
    {
        // The same certificate, with its length in one more byte: its bytes are not the ones that .NET would show.
        byte[] longer = [0x30, 0x83, 0, .. Person.RawData[2..]];
        AssertInvalidFile(() => new CmsFileBuilder { Certificates = [longer] }.Inspect());
    }

    [Fact]
    public void RefusesACertificateWithAFourthPart()
    {
        var parts = new AsnReader(Person.RawData, AsnEncodingRules.DER).ReadSequence();
        var fourParts = Encode(w =>
        {
            using (w.PushSequence())
            {
                while (parts.HasData) w.WriteEncodedValue(parts.ReadEncodedValue().Span);
                w.WriteNull();
            }
        });
        AssertInvalidFile(() => new CmsFileBuilder { Certificates = [fourParts] }.Inspect());
    }

    [Fact]
    public void ACopyWithAnotherLengthInsideIsNeverTakenAsTheSame()
    {
        // The algorithm after the signed part, with one length in one more byte. Linux shows the bytes of the original.
        var parts = new AsnReader(Person.RawData, AsnEncodingRules.DER).ReadSequence();
        var signed = parts.ReadEncodedValue().ToArray();
        var algorithm = parts.ReadEncodedValue().ToArray();
        byte[] rest = [.. signed, 0x30, (byte)(algorithm[1] + 1), 6, 0x81, .. algorithm[3..], .. parts.ReadEncodedValue().Span];
        byte[] copy = [0x30, 0x82, (byte)(rest.Length >> 8), (byte)rest.Length, .. rest];
        CmsSignatureInfo? info = null;
        var refused = Record.Exception(() => info = new CmsFileBuilder { Certificates = [Person.RawData, copy] }.Inspect());
        if (refused is null) AssertFails("signer_certificate_ambiguous", info!);
        else AssertInvalidFile(() => throw refused);
    }

    [Theory]
    [InlineData(0x80, 20, true)] // and a leading zero
    [InlineData(0x01, 21, true)]
    [InlineData(0x80, 21, false)]
    [InlineData(0x01, 22, false)]
    public void RefusesASerialNumberOver21Bytes(byte first, int length, bool accepted)
    {
        // SignedCms looks a certificate up in a time that grows with the square of its serial number.
        byte[] serial = [first, .. new byte[length - 1]];
        using var certificate = Issue(Key, serial);
        var file = new CmsFileBuilder { Certificates = [certificate.RawData], Id = IssuerAndSerial(certificate) };
        if (accepted) Assert.Equal(Passed, file.Inspect().Status);
        else AssertInvalidFile(() => file.Inspect());
        // Also one that no signer names.
        var other = new CmsFileBuilder { Certificates = [Person.RawData, certificate.RawData] };
        if (accepted) Assert.Equal(Passed, other.Inspect().Status);
        else AssertInvalidFile(() => other.Inspect());
    }

    [Theory]
    [InlineData("300A3008A006A00486026869", true)] // a full address
    [InlineData("300A3008A006A00486026869", false, true)] // twice
    [InlineData("300A3008A006A004860268690500", false)] // one more value after the list
    [InlineData("300C300AA008A004860268690500", false)] // and after the address
    [InlineData("0500", false)]
    public void RefusesCrlAddressesThatCannotBeRead(string value, bool accepted, bool twice = false)
    {
        var points = Convert.FromHexString(value);
        X509Extension[] extensions = [new("2.5.29.31", points, false), new("2.5.29.99", points, false)];
        using var certificate = Issue(Key, extensions);
        var der = certificate.RawData;
        // .NET does not make a certificate with an extension twice.
        if (twice) der[der.AsSpan().IndexOf(new byte[] { 0x55, 0x1D, 99 }) + 2] = 31;
        var file = new CmsFileBuilder { Certificates = [Person.RawData, der] };
        if (accepted) Assert.Equal(Passed, file.Inspect().Status);
        else AssertInvalidFile(() => file.Inspect());
    }

    [Fact]
    public void TheIssuerAndTheSerialNumberAreBothCompared()
    {
        byte[] Named(string issuer, params byte[] end) => Encode(w =>
        {
            using (w.PushSequence())
            {
                w.WriteEncodedValue(new X500DistinguishedName(issuer).RawData);
                w.WriteInteger(Person.SerialNumberBytes.Span);
                if (end.Length > 0) w.WriteEncodedValue(end);
            }
        });
        Assert.Equal(Passed, new CmsFileBuilder { Id = Named("CN=TEST-ONLY ROOT") }.Inspect().Status);
        AssertFails("signer_certificate_missing", new CmsFileBuilder { Id = Named("CN=TEST-ONLY OTHER") }.Inspect());
        AssertFails("signer_certificate_missing", new CmsFileBuilder { Id = Named("CN=TEST-ONLY ROOT", 5, 0) }.Inspect());
    }

    [Fact]
    public void ASigningTimeOfAnotherTypeIsMalformed()
    {
        var text = Encode(w => w.WriteCharacterString(UniversalTagNumber.UTF8String, "20240510120000Z"));
        AssertFails("malformed_signed_attributes",
            new CmsFileBuilder { Attributes = [.. Required(), Attribute("1.2.840.113549.1.9.5", text)] }.Inspect());
    }

    [Fact]
    public void ReadsTheWholeAlgorithmProtection()
    {
        CmsSignatureInfo With(params byte[] end) => new CmsFileBuilder
        {
            Attributes = [.. Required(), Attribute("1.2.840.113549.1.9.52", Encode(w =>
            {
                using (w.PushSequence())
                {
                    WriteAlgorithm(w, Sha256, [5, 0]);
                    WriteAlgorithm(w, "1.2.840.113549.1.1.1", [5, 0], new Asn1Tag(TagClass.ContextSpecific, 1));
                    if (end.Length > 0) w.WriteEncodedValue(end);
                }
            }))],
        }.Inspect();
        Assert.Equal(Passed, With().Status);
        AssertFails("malformed_signed_attributes", With(5, 0));
    }

    [Fact]
    public void ChecksTheOptionsBeforeTheRequest()
    {
        void Refuses(string rule, string field, CmsSignatureOptions options) =>
            AssertRefuses(CryptoErrorKind.InvalidArgument, rule, field, () => CmsSignature.Inspect(null, null, options));
        Refuses("C-OPT-2", "rootsPem", new() { RootsPem = [Root.ExportCertificatePem(), null!] });
        Refuses("C-OPT-2", "intermediatesPem", new() { IntermediatesPem = ["x", null!] });
        Refuses("C-OPT-2", "rootsPem", new() { RootsPem = [Root.ExportCertificatePem(), "not-a-pem"] });
        Refuses("C-SIG-10", "now", new() { Now = "2026-2-3" });
        Refuses("C-SIG-10", "now", new() { Now = "" });
        AssertRefuses(CryptoErrorKind.InvalidInput, "cmsSignature.R1", "content", () => CmsSignature.Inspect(null, new byte[1]));
        AssertInvalidFile(() => CmsSignature.Inspect(Document, null));
    }

    [Theory]
    [InlineData("202405101200.5Z")]
    [InlineData("2024051012+0000")]
    [InlineData("2024051012-0300")]
    [InlineData("202405101200000")]
    [InlineData("20241310120000Z")]
    [InlineData("20240230120000Z")]
    public void RefusesASigningTimeThatIsNotOne(string time)
    {
        var tc = Shared.Case("generalized_time");
        var changed = Replace(tc, "20240510120000Z"u8, Encoding.ASCII.GetBytes(time));
        var signer = AssertFails("malformed_signed_attributes", CmsSignature.Inspect(Shared.Content(tc), changed, Shared.Options(tc)));
        Assert.Null(signer.ClaimedSigningTime);
    }

    private static byte[] Replace(System.Text.Json.JsonElement tc, ReadOnlySpan<byte> from, ReadOnlySpan<byte> to)
    {
        var file = Shared.Signature(tc);
        var at = file.AsSpan().IndexOf(from);
        Assert.True(at > 0);
        to.CopyTo(file.AsSpan(at));
        return file;
    }

    /// <summary>
    /// A person without the key identifier extension, and a genuine one whose extension is the hash of the first one's
    /// key. SignedCms takes the first for that identifier: the name of the other would come out with a good signature.
    /// </summary>
    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public void AComputedKeyIdentifierNamesNoCertificate(bool otherOrder)
    {
        var id = new X509SubjectKeyIdentifierExtension(Person.PublicKey, false);
        var keyId = id.SubjectKeyIdentifierBytes.ToArray();
        using var otherKey = RSA.Create(2048);
        using var other = Issue(otherKey, id);
        List<byte[]> both = otherOrder ? [other.RawData, Person.RawData] : [Person.RawData, other.RawData];
        AssertFails("signature_mismatch", new CmsFileBuilder { Id = KeyId(keyId), Certificates = both }.Inspect());
        AssertFails("signer_certificate_missing", new CmsFileBuilder { Id = KeyId(keyId) }.Inspect());
    }

    [Fact]
    public void ACertificateThatCannotBeReadIsNotSkipped()
    {
        // Skipped, a changed copy of the certificate would not make the signer ambiguous.
        var broken = Person.RawData;
        broken[4] = 0x31; // the TBSCertificate is a SET
        AssertInvalidFile(() => new CmsFileBuilder { Certificates = [Person.RawData, broken] }.Inspect());
    }

    [Fact]
    public void AnExtensionThatCannotBeReadNeverPasses()
    {
        using var badUsage = Issue(Key, new X509Extension("2.5.29.37", [2, 1, 1], false));
        var signer = AssertFails("certificate_not_accepted",
            new CmsFileBuilder { Id = IssuerAndSerial(badUsage), Certificates = [badUsage.RawData] }.Inspect());
        Assert.Equal("invalid_chain", signer.CertificateFailure);

        using var badKeyId = Issue(Key, new X509Extension("2.5.29.14", [12, 1, 1], false));
        AssertFails("signer_certificate_missing",
            new CmsFileBuilder { Id = KeyId([1]), Certificates = [badKeyId.RawData] }.Inspect());
    }

    public static TheoryData<string, string> Bindings()
    {
        var hash = Encode(w => w.WriteOctetString(SHA256.HashData(Person.RawData)));
        byte[] Sequence(params byte[][] parts) => Encode(w =>
        {
            using (w.PushSequence())
            {
                foreach (var part in parts) w.WriteEncodedValue(part);
            }
        });
        var id = Sequence(hash);
        return new TheoryData<string, string>
        {
            { "", Convert.ToHexString(Sequence(Sequence(id))) },
            { "", Convert.ToHexString(Sequence(Sequence(Sequence(hash, Sequence())), Sequence())) },
            { "signer_certificate_mismatch", Convert.ToHexString(Sequence(Sequence())) },
            { "signer_certificate_mismatch", Convert.ToHexString(Sequence(Sequence(id, [5, 0]))) },
            { "signer_certificate_mismatch", Convert.ToHexString(Sequence(Sequence(id), [5, 0])) },
            { "signer_certificate_mismatch", Convert.ToHexString(Sequence(Sequence(id), Sequence(), Sequence())) },
            { "signer_certificate_mismatch", Convert.ToHexString(Sequence(Sequence(Sequence(hash, Sequence(), [5, 0])))) },
            { "signer_certificate_mismatch", "0500" },
        };
    }

    [Theory]
    [MemberData(nameof(Bindings))]
    public void ReadsTheWholeBinding(string failure, string binding)
    {
        var info = new CmsFileBuilder { Attributes = [.. Required(), Attribute(BindingV2, Convert.FromHexString(binding))] }.Inspect();
        Assert.Equal(failure, info.Signers[0].FailureReason ?? "");
    }

    [Fact]
    public void ASignedAttributeThatIsNotOneIsMalformed()
    {
        AssertFails("malformed_signed_attributes", new CmsFileBuilder { Attributes = [.. Required(), [5, 0]] }.Inspect());
        AssertFails("malformed_signed_attributes",
            new CmsFileBuilder { Attributes = [.. Required(), [0x30, 7, 6, 1, 42, 0x31, 0, 5, 0]] }.Inspect());
    }

    /// <summary>An algorithm that is not read is never told as a bad signature (cmsSignature.R4).</summary>
    [Fact]
    public void OddParametersAreAnUnsupportedAlgorithm()
    {
        AssertFails("unsupported_algorithm", new CmsFileBuilder { Parameters = [2, 1, 1] }.Inspect());
        AssertFails("unsupported_algorithm", new CmsFileBuilder { SignatureParameters = [2, 1, 1] }.Inspect());
    }

    [Theory]
    [InlineData("020101")]
    [InlineData("30030A0101")]
    [InlineData("A003020101")]
    public void ASignerNameThatCannotBeReadNamesNoCertificate(string id) =>
        AssertFails("signer_certificate_missing", new CmsFileBuilder { Id = Convert.FromHexString(id) }.Inspect());

    private static CmsFileBuilder Deep(string place, int depth)
    {
        var value = Nested(depth);
        return place switch
        {
            "unsigned attribute" => new() { Unsigned = [Attribute(TimeStamp, value)] },
            "signed attribute" => new() { Attributes = [.. Required(), Attribute(TimeStamp, value)] },
            "binding" => new() { Attributes = [.. Required(), Attribute(BindingV2, value)] },
            "parameters" => new() { Parameters = value },
            "certificate" => new() { Certificates = [Person.RawData, value] },
            "signer name" => new() { Id = Encode(w => { using (w.PushSequence()) { w.WriteEncodedValue(value); w.WriteInteger(1); } }) },
            _ => throw new ArgumentOutOfRangeException(nameof(place)),
        };
    }

    /// <summary>The value of an unsigned attribute is at level 9 of the file.</summary>
    [Fact]
    public void TakesFiftyLevelsAndNoMore()
    {
        Assert.Equal(Passed, Deep("unsigned attribute", 42).Inspect().Status);
        AssertInvalidFile(() => Deep("unsigned attribute", 43).Inspect());
    }

    /// <summary>A stack that overflows would end the process, and all the tests with it.</summary>
    [Theory]
    [InlineData("unsigned attribute")]
    [InlineData("signed attribute")]
    [InlineData("binding")]
    [InlineData("parameters")]
    [InlineData("certificate")]
    [InlineData("signer name")]
    public void AVeryDeepFileIsRefusedOnASmallStack(string place) => OnASmallStack(() =>
    {
        foreach (var depth in (int[])[60, 5_000, 100_000]) AssertInvalidFile(() => Deep(place, depth).Inspect());
        Assert.Equal(Passed, new CmsFileBuilder().Inspect().Status);
    });

    /// <summary>The value of an extension is bytes to the file, so only the platform sees how deep it is.</summary>
    [Theory]
    [InlineData("2.5.29.17")]
    [InlineData("2.5.29.19")]
    [InlineData("2.5.29.30")]
    [InlineData("2.5.29.32")]
    [InlineData("2.5.29.37")]
    [InlineData("1.2.3.4")]
    public void AVeryDeepExtensionGivesAResultOnASmallStack(string oid) => OnASmallStack(() =>
    {
        using var deep = Issue(Key, new X509Extension(oid, Nested(100_000), false));
        var builder = new CmsFileBuilder { Id = IssuerAndSerial(deep), Certificates = [deep.RawData] };
        Assert.Contains(builder.Inspect().Signers[0].FailureReason, (string?[])[null, "certificate_not_accepted"]);
    });

    [Fact]
    public void AVeryDeepFileOfUnknownLengthsIsRefusedOnASmallStack() => OnASmallStack(() =>
    {
        var deep = new byte[CmsSignature.MaxSignatureBytes];
        for (int i = 0; i < deep.Length; i += 2) (deep[i], deep[i + 1]) = (0x30, 0x80);
        AssertInvalidFile(() => CmsSignature.Inspect(Document, deep));
    });

    private static void OnASmallStack(Action test)
    {
        Exception? failure = null;
        var thread = new Thread(() => failure = Record.Exception(test), 128 * 1024);
        thread.Start();
        thread.Join();
        Assert.Null(failure);
    }

    [Fact]
    public void ACertificateWithAnAddressMakesNoCall()
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        var address = $"http://127.0.0.1:{((IPEndPoint)listener.LocalEndpoint).Port}/ca.crt";
        using var unknownCa = RSA.Create(2048);
        var request = new CertificateRequest("CN=TEST-ONLY PERSON", Key, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        request.CertificateExtensions.Add(new X509KeyUsageExtension(X509KeyUsageFlags.DigitalSignature, true));
        request.CertificateExtensions.Add(new X509AuthorityInformationAccessExtension([address], [address]));
        using var person = request.Create(
            new X500DistinguishedName("CN=TEST-ONLY MISSING CA"), X509SignatureGenerator.CreateForRSA(unknownCa, RSASignaturePadding.Pkcs1),
            DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddDays(1), [7]);
        var signer = AssertFails("certificate_not_accepted",
            new CmsFileBuilder { Id = IssuerAndSerial(person), Certificates = [person.RawData] }.Inspect());
        Assert.Equal("unknown_root", signer.CertificateFailure);
        Assert.False(listener.Pending());
    }

    /// <summary>Whatever byte is changed, only a documented error comes out, and never a pass with another person.</summary>
    [Fact]
    public void AChangedByteNeverEscapesAsAnotherException()
    {
        var tc = Shared.Case("sha256_bound");
        var (content, file, options) = (Shared.Content(tc), Shared.Signature(tc), Shared.Options(tc));
        for (int i = 0; i < file.Length; i++)
        {
            var changed = file.ToArray();
            changed[i] ^= 0x41;
            try
            {
                foreach (var signer in CmsSignature.Inspect(content, changed, options).Signers)
                {
                    Assert.Equal(signer.FailureReason is null, signer.Certificate is not null);
                    Assert.Equal(signer.FailureReason is null ? "12345678909" : null, signer.Certificate?.Cpf);
                }
            }
            catch (BrasilInterfaceCryptoException ex)
            {
                Assert.Equal(CryptoErrorKind.InvalidInput, ex.Kind);
            }
        }
    }
}
