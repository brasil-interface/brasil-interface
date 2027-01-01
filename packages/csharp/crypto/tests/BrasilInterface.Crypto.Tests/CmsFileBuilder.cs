using System.Formats.Asn1;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;

namespace BrasilInterface.Crypto.Tests;

/// <summary>Makes a signature file piece by piece, also a wrong one. The certificates are invented and the keys stay in memory.</summary>
internal sealed class CmsFileBuilder
{
    public const string Sha256 = "2.16.840.1.101.3.4.2.1";
    public const string BindingV2 = "1.2.840.113549.1.9.16.2.47";
    public static readonly byte[] Document = [1, 2, 3];
    public static readonly RSA Key = RSA.Create(2048);
    public static readonly X509Certificate2 Root = MakeRoot();
    public static readonly X509Certificate2 Person = Issue(Key);
    public static readonly CmsSignatureOptions Options = new() { RootsPem = [Root.ExportCertificatePem()] };

    private static readonly Asn1Tag Tag0 = new(TagClass.ContextSpecific, 0);
    private static readonly Asn1Tag Tag1 = new(TagClass.ContextSpecific, 1);

    public List<byte[]> Certificates { get; init; } = [Person.RawData];
    public List<byte[]> Attributes { get; init; } = Required();
    public List<byte[]> Unsigned { get; init; } = [];
    public byte[]? Id { get; init; }
    public byte[] Parameters { get; init; } = [5, 0];
    public byte[] SignatureParameters { get; init; } = [5, 0];

    /// <summary>How many times the person signs, each with one more attribute, so that no signature is there twice.</summary>
    public int Signers { get; init; } = 1;

    /// <summary>The structure that gets one more value at its end.</summary>
    public string? ExtraIn { get; init; }

    public static List<byte[]> Required() =>
    [
        Attribute("1.2.840.113549.1.9.3", Encode(w => w.WriteObjectIdentifier("1.2.840.113549.1.7.1"))),
        Attribute("1.2.840.113549.1.9.4", Encode(w => w.WriteOctetString(SHA256.HashData(Document)))),
    ];

    private static X509Certificate2 MakeRoot()
    {
        using var key = RSA.Create(2048);
        var request = new CertificateRequest("CN=TEST-ONLY ROOT", key, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        request.CertificateExtensions.Add(new X509BasicConstraintsExtension(true, false, 0, true));
        return request.CreateSelfSigned(DateTimeOffset.UtcNow.AddDays(-9), DateTimeOffset.UtcNow.AddDays(9));
    }

    public static X509Certificate2 Issue(RSA key, params X509Extension[] extensions) =>
        Issue(key, RandomNumberGenerator.GetBytes(8), extensions);

    public static X509Certificate2 Issue(RSA key, byte[] serial, params X509Extension[] extensions)
    {
        var request = new CertificateRequest("CN=TEST-ONLY PERSON", key, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        request.CertificateExtensions.Add(new X509KeyUsageExtension(X509KeyUsageFlags.DigitalSignature, true));
        foreach (var extension in extensions) request.CertificateExtensions.Add(extension);
        return request.Create(Root, DateTimeOffset.UtcNow.AddDays(-8), DateTimeOffset.UtcNow.AddDays(8), serial);
    }

    public static byte[] Encode(Action<AsnWriter> write, AsnEncodingRules rules = AsnEncodingRules.DER)
    {
        var writer = new AsnWriter(rules);
        write(writer);
        return writer.Encode();
    }

    public static byte[] Attribute(string oid, params byte[][] values) => Encode(w =>
    {
        using (w.PushSequence())
        {
            w.WriteObjectIdentifier(oid);
            using (w.PushSetOf()) WriteAll(w, values);
        }
    });

    /// <summary>A value inside so many SEQUENCEs, built from the inside out, because a writer that nests is slow.</summary>
    public static byte[] Nested(int depth)
    {
        var parts = new List<byte[]>();
        for (int i = 0, length = 0; i < depth; i++)
        {
            byte[] header = length switch
            {
                < 0x80 => [0x30, (byte)length],
                < 0x100 => [0x30, 0x81, (byte)length],
                < 0x10000 => [0x30, 0x82, (byte)(length >> 8), (byte)length],
                _ => [0x30, 0x83, (byte)(length >> 16), (byte)(length >> 8), (byte)length],
            };
            parts.Add(header);
            length += header.Length;
        }
        parts.Reverse();
        return [.. parts.SelectMany(p => p)];
    }

    public static byte[] IssuerAndSerial(X509Certificate2 certificate) => Encode(w =>
    {
        using (w.PushSequence())
        {
            w.WriteEncodedValue(certificate.IssuerName.RawData);
            w.WriteInteger(certificate.SerialNumberBytes.Span);
        }
    });

    public static byte[] KeyId(byte[] id) => Encode(w => w.WriteOctetString(id, Tag0));

    private static void WriteAll(AsnWriter writer, IEnumerable<byte[]> values)
    {
        foreach (var value in values) writer.WriteEncodedValue(value);
    }

    /// <summary>The parameters can be more than one value.</summary>
    public static void WriteAlgorithm(AsnWriter writer, string oid, byte[] parameters, Asn1Tag? tag = null)
    {
        using (writer.PushSequence(tag))
        {
            writer.WriteObjectIdentifier(oid);
            for (ReadOnlySpan<byte> rest = parameters; !rest.IsEmpty;)
            {
                AsnDecoder.ReadEncodedValue(rest, AsnEncodingRules.BER, out _, out _, out var size);
                writer.WriteEncodedValue(rest[..size]);
                rest = rest[size..];
            }
        }
    }

    private void WriteSigner(AsnWriter w, int number, Action<string> end)
    {
        byte[][] attributes = number == 0 ? [.. Attributes] : [.. Attributes, Attribute($"1.2.3.{number}", [5, 0])];
        var signedBytes = Encode(set =>
        {
            using (set.PushSetOf()) WriteAll(set, attributes);
        });
        var signature = Key.SignData(signedBytes, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        using (w.PushSequence())
        {
            w.WriteInteger(1);
            w.WriteEncodedValue(Id ?? IssuerAndSerial(Person));
            WriteAlgorithm(w, Sha256, Parameters);
            using (w.PushSetOf(Tag0)) WriteAll(w, attributes);
            WriteAlgorithm(w, "1.2.840.113549.1.1.1", SignatureParameters);
            w.WriteOctetString(signature);
            if (Unsigned.Count > 0)
            {
                using (w.PushSetOf(Tag1)) WriteAll(w, Unsigned);
            }
            end("SignerInfo");
        }
    }

    public byte[] Build()
    {
        // BER, to take a certificate that is not DER.
        return Encode(w =>
        {
            void End(string place)
            {
                if (ExtraIn == place) w.WriteNull();
            }

            using (w.PushSequence())
            {
                w.WriteObjectIdentifier("1.2.840.113549.1.7.2");
                using (w.PushSequence(Tag0))
                {
                    using (w.PushSequence())
                    {
                        w.WriteInteger(1);
                        using (w.PushSetOf()) WriteAlgorithm(w, Sha256, [5, 0]);
                        using (w.PushSequence()) w.WriteObjectIdentifier("1.2.840.113549.1.7.1");
                        using (w.PushSetOf(Tag0)) WriteAll(w, Certificates);
                        using (w.PushSetOf())
                        {
                            for (int i = 0; i < Signers; i++) WriteSigner(w, i, End);
                        }
                        End("SignedData");
                    }
                    End("content");
                }
                End("ContentInfo");
            }
            End("file");
        }, AsnEncodingRules.BER);
    }

    public CmsSignatureInfo Inspect() => CmsSignature.Inspect(Document, Build(), Options);
}
