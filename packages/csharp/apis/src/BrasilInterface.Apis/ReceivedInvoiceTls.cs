using System.Net.Security;
using System.Security.Authentication;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text.RegularExpressions;

namespace BrasilInterface.Apis;

/// <summary>The company's certificate and key, and the TLS that shows them, for one call (receivedInvoice.R1, R2, R10). They stay in memory, and Dispose lets them go.</summary>
internal sealed class ReceivedInvoiceTls(string fn) : IDisposable
{
    private const string Rule = "receivedInvoice.R2";
    private static readonly int[] X509Versions = [1, 2, 3];
    private static readonly string[] KeyLabels = ["PRIVATE KEY", "RSA PRIVATE KEY", "EC PRIVATE KEY"];
    private static readonly Regex Begin = new("-----BEGIN ", RegexOptions.CultureInvariant);
    private static readonly Regex Block = new(@"-----BEGIN (?<label>[A-Z0-9 ]+)-----.*?-----END \k<label>-----", RegexOptions.CultureInvariant | RegexOptions.Singleline);
    // Whatever the settings of the machine allow (receivedInvoice.R1). Read from text because CA5398 wants the choice left to the machine.
    private static readonly SslProtocols Versions = Enum.Parse<SslProtocols>("Tls12, Tls13");
    private readonly List<IDisposable> _held = [];

    /// <summary>
    /// Whether .NET can show a certificate whose key is only in memory. On Windows it cannot (Schannel takes only a key of a key store, so EphemeralKeySet fails too), and it adds the other certificates to a store of the machine or the user.
    /// On macOS it writes the key to a temporary keychain, which is a file. Tests replace it.
    /// </summary>
    internal static bool TakesKeyInMemory { get; set; } = OperatingSystem.IsLinux();

    /// <summary>Makes the transport of a call. Tests that must send nothing replace it, one at a time.</summary>
    internal static Func<SslClientAuthenticationOptions, HttpMessageHandler> Connector { get; set; } = tls => new OneTryHandler { Tls = tls };

    public void Dispose() => _held.ForEach(each => each.Dispose());

    /// <summary>The certificates of a PEM text, or invalid_argument.</summary>
    internal X509Certificate2[] CertificatesOf(string field, string rule, string? pem)
    {
        X509Certificate2[]? certificates = Attempt(() =>
        {
            X509Certificate2[] found = [.. BlocksOf(pem, "CERTIFICATE").Select(CertificateOf)];
            // .NET reads the public key only when asked.
            using RSA? rsa = found.FirstOrDefault()?.GetRSAPublicKey();
            using ECDsa? ec = found.FirstOrDefault()?.GetECDsaPublicKey();
            // .NET takes any number as the version.
            return found.All(each => X509Versions.Contains(each.Version)) ? found : [];
        });
        return certificates is { Length: > 0 }
            ? certificates
            : throw BrasilInterfaceApiException.BadArgument(fn, field, rule, $"{field} must be certificates in PEM");
    }

    private X509Certificate2 CertificateOf(string block) => Hold(X509Certificate2.CreateFromPem(block));

    /// <summary>The key, or invalid_argument for one that is encrypted or not RSA or EC. Out of Linux it stops before it reads the key.</summary>
    internal AsymmetricAlgorithm PrivateKeyOf(string? pem)
    {
        if (!TakesKeyInMemory)
        {
            throw new BrasilInterfaceApiException(ApiErrorKind.Network, fn, "C-ERR-2", $"{fn}: works on Linux only: on Windows and macOS the TLS of .NET takes no key that is only in memory");
        }

        string block = BlocksOf(pem, KeyLabels).FirstOrDefault() ?? "";
        return KeyOf(Hold(RSA.Create()), block) ?? KeyOf(Hold(ECDsa.Create()), block)
            ?? throw BrasilInterfaceApiException.BadArgument(fn, "privateKeyPem", Rule, "privateKeyPem must be an RSA or EC key in PEM, not encrypted");
    }

    /// <summary>The key with what the block says, or null for a block of another kind of key.</summary>
    private static AsymmetricAlgorithm? KeyOf(AsymmetricAlgorithm key, string block) => Attempt(() =>
    {
        key.ImportFromPem(block);
        return key;
    });

    /// <summary>
    /// The TLS of the company, or invalid_argument for a key of another certificate or a certificate that the TLS refuses.
    /// It always checks the server: against the roots alone, or, when there are none, against what the platform trusts. It downloads nothing.
    /// </summary>
    internal async Task<SslClientAuthenticationOptions> OptionsOfAsync(X509Certificate2[] chain, AsymmetricAlgorithm key, X509Certificate2[] roots, CancellationToken cancellationToken)
    {
        var context = SslStreamCertificateContext.Create(OwnOf(chain[0], key), [.. chain[1..]], offline: true);
        if (await IsRefusedAsync(context, cancellationToken).ConfigureAwait(false))
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "certificatePem", Rule, "certificatePem has a certificate that the TLS refuses");
        }

        var policy = new X509ChainPolicy { DisableCertificateDownloads = true, RevocationMode = X509RevocationMode.NoCheck };
        if (roots.Length > 0)
        {
            policy.TrustMode = X509ChainTrustMode.CustomRootTrust;
            policy.CustomTrustStore.AddRange(roots);
        }

        // With TLS resumption .NET would keep the certificate and its key in a cache after the call.
        return new SslClientAuthenticationOptions { EnabledSslProtocols = Versions, ClientCertificateContext = context, CertificateChainPolicy = policy, AllowTlsResume = false };
    }

    /// <summary>The certificate with its key, or invalid_argument when the key is of another one.</summary>
    private X509Certificate2 OwnOf(X509Certificate2 certificate, AsymmetricAlgorithm key) =>
        Attempt(() => Hold(key is RSA rsa ? certificate.CopyWithPrivateKey(rsa) : certificate.CopyWithPrivateKey((ECDsa)key)))
            ?? throw BrasilInterfaceApiException.BadArgument(fn, "privateKeyPem", Rule, "privateKeyPem is not the key of certificatePem");

    /// <summary>
    /// Whether the TLS refuses the certificate, such as one with a weak key. .NET finds out only in the middle of a handshake, so this starts one in memory, where the certificate is the one of the server.
    /// The client leaves after its first message: with a good certificate the server then says that the stream ended.
    /// </summary>
    private static async Task<bool> IsRefusedAsync(SslStreamCertificateContext context, CancellationToken cancellationToken)
    {
        using var hello = new MemoryStream();
        using var client = new SslStream(hello, leaveInnerStreamOpen: true);
        using var server = new SslStream(hello, leaveInnerStreamOpen: true);
        await client.AuthenticateAsClientAsync(new SslClientAuthenticationOptions { TargetHost = "localhost", AllowTlsResume = false }, cancellationToken).ConfigureAwait(ConfigureAwaitOptions.SuppressThrowing);
        hello.Position = 0;
        Task answer = server.AuthenticateAsServerAsync(new SslServerAuthenticationOptions { ServerCertificateContext = context, AllowTlsResume = false }, cancellationToken);
        await answer.ConfigureAwait(ConfigureAwaitOptions.SuppressThrowing);
        return answer.Exception?.InnerException is AuthenticationException;
    }

    /// <summary>The blocks of these labels in a PEM text. None when a block, of any label, begins and does not end.</summary>
    private static IEnumerable<string> BlocksOf(string? pem, params string[] labels)
    {
        string text = pem ?? "";
        MatchCollection blocks = Block.Matches(text);
        return Begin.Count(text) == blocks.Count ? blocks.Where(block => labels.Contains(block.Groups["label"].Value)).Select(block => block.Value) : [];
    }

    /// <summary>What a reader of .NET gives, or null for its refusal: that error may quote the text, so it goes nowhere.</summary>
    private static T? Attempt<T>(Func<T> read)
        where T : class
    {
        try
        {
            return read();
        }
        catch (CryptographicException)
        {
            return null;
        }
        catch (ArgumentException)
        {
            return null;
        }
        catch (PlatformNotSupportedException)
        {
            return null; // a curve that is not known here
        }
    }

    private T Hold<T>(T each)
        where T : IDisposable
    {
        _held.Add(each);
        return each;
    }
}
