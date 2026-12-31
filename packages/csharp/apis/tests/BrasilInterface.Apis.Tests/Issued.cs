using System.Net;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;

namespace BrasilInterface.Apis.Tests;

/// <summary>An invented certificate and its key, both made in this run. None is ever saved.</summary>
internal sealed record Issued(X509Certificate2 Certificate, AsymmetricAlgorithm Key)
{
    private static readonly List<AsymmetricAlgorithm> Keys = [];
    private static readonly DateTimeOffset Yesterday = DateTimeOffset.UtcNow.AddDays(-1);
    private static readonly DateTimeOffset Tomorrow = Yesterday.AddDays(2);

    internal string CertificatePem => Certificate.ExportCertificatePem();

    /// <summary>PKCS 8.</summary>
    internal string KeyPem => Key.ExportPkcs8PrivateKeyPem();

    /// <summary>An authority with its own signature.</summary>
    internal static Issued Root(string name)
    {
        ECDsa key = NewKey();
        return new Issued(RequestOf(name, key, authority: true).CreateSelfSigned(Yesterday, Tomorrow), key);
    }

    /// <summary>An authority under this one.</summary>
    internal Issued Authority(string name) => Signed(name, NewKey(), authority: true);

    /// <summary>The certificate of a company under this one, for this purpose and with this address of its issuer when there is one.</summary>
    internal Issued Company(string name, AsymmetricAlgorithm? key = null, string? purpose = null, string? issuerUrl = null) =>
        Signed(name, key ?? NewKey(), purpose: purpose, issuerUrl: issuerUrl);

    /// <summary>The certificate of a server at an address, under this one.</summary>
    internal Issued Server(string address, string? purpose = null) =>
        Signed("Invented Server", NewKey(), address: address, purpose: purpose);

    /// <summary>The certificate with these bytes of its DER, in hex, changed, from a place on.</summary>
    internal string DamagedPem(string from, string to, int start = 0)
    {
        return Changed("CERTIFICATE", Certificate.RawData, from, to, start);
    }

    /// <summary>The key with these bytes of its DER, in hex, changed.</summary>
    internal string DamagedKeyPem(string from, string to) => Changed("PRIVATE KEY", Key.ExportPkcs8PrivateKey(), from, to, 0);

    private static string Changed(string label, byte[] bytes, string from, string to, int start)
    {
        string der = Convert.ToHexString(bytes);
        int at = der.IndexOf(from, start * 2, StringComparison.Ordinal);
        return PemEncoding.WriteString(label, Convert.FromHexString(der[..at] + to + der[(at + from.Length)..])) + "\n";
    }

    private static ECDsa NewKey() => Kept(ECDsa.Create(ECCurve.NamedCurves.nistP256));

    /// <summary>An RSA key.</summary>
    internal static RSA NewRsaKey(int bits) => Kept(RSA.Create(bits));

    /// <summary>The keys live as long as the run, as their certificates do.</summary>
    private static T Kept<T>(T key)
        where T : AsymmetricAlgorithm
    {
        Keys.Add(key);
        return key;
    }

    private static CertificateRequest RequestOf(string name, AsymmetricAlgorithm key, bool authority)
    {
        var subject = new X500DistinguishedName($"CN={name}");
        CertificateRequest request = key is RSA rsa
            ? new CertificateRequest(subject, rsa, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1)
            : new CertificateRequest(subject, (ECDsa)key, HashAlgorithmName.SHA256);
        if (authority)
        {
            request.CertificateExtensions.Add(new X509BasicConstraintsExtension(true, false, 0, true));
        }

        return request;
    }

    private Issued Signed(string name, AsymmetricAlgorithm key, bool authority = false, string? address = null, string? purpose = null, string? issuerUrl = null)
    {
        CertificateRequest request = RequestOf(name, key, authority);
        if (address is not null)
        {
            var names = new SubjectAlternativeNameBuilder();
            names.AddIpAddress(IPAddress.Parse(address));
            request.CertificateExtensions.Add(names.Build());
        }

        if (purpose is not null)
        {
            request.CertificateExtensions.Add(new X509EnhancedKeyUsageExtension([new Oid(purpose)], true));
        }

        if (issuerUrl is not null)
        {
            request.CertificateExtensions.Add(new X509AuthorityInformationAccessExtension(null, [issuerUrl]));
        }

        var signer = X509SignatureGenerator.CreateForECDsa((ECDsa)Key);
        return new Issued(request.Create(Certificate.SubjectName, signer, Yesterday, Tomorrow, RandomNumberGenerator.GetBytes(8)), key);
    }
}
