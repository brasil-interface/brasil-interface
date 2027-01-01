using System.Diagnostics;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.Json.Nodes;
using System.Xml.Linq;
using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>The parts of receivedInvoice of C# alone: the wire, the TLS, the key, what stays hidden. What every language must answer alike is in ReceivedInvoiceCasesTests.</summary>
public sealed class ReceivedInvoiceTests : IDisposable
{
    private const string List = "listSince";
    private const string Head = "HTTP/1.1 200 OK\r\n";
    private const string ServerPurpose = "1.3.6.1.5.5.7.3.1";
    private const string ClientPurpose = "1.3.6.1.5.5.7.3.2";
    private static readonly string Answer = ReceivedInvoiceCases.RecipeText(new JsonObject { ["text"] = "empty" });
    private static readonly string[] CompanyChain = [ReceivedInvoiceCases.Company.Certificate.Thumbprint, ReceivedInvoiceCases.Middle.Certificate.Thumbprint];
    private readonly ReceivedInvoiceServer _server = new(ReceivedInvoiceCases.Server);

    public ReceivedInvoiceTests() => _server.Serve(200, "", Answer);

    public void Dispose() => _server.Dispose();

    private static Task<object?> CallAsync(string url, JsonNode? change = null, TimeSpan? timeout = null)
    {
        ReceivedInvoiceOptions options = ReceivedInvoiceCases.OptionsOf(url)!;
        return ReceivedInvoiceCases.CallAsync(List, change ?? new JsonObject(), timeout is { } limit ? options with { Timeout = limit } : options);
    }

    private static Task<BrasilInterfaceApiException> FailureAsync(string url, JsonNode? change = null, TimeSpan? timeout = null) =>
        ReceivedInvoiceCases.RefusedAsync(() => CallAsync(url, change, timeout));

    private static void IsNetwork(BrasilInterfaceApiException error)
    {
        Assert.Equal(ApiErrorKind.Network, error.Kind);
        Assert.Equal("C-ERR-2", error.Rule);
    }

    /// <summary>Runs with another transport, and gives the TLS it was asked for.</summary>
    private static async Task<List<SslClientAuthenticationOptions>> WithAsync(Func<SslClientAuthenticationOptions, HttpMessageHandler>? connector, Func<Task> run)
    {
        Func<SslClientAuthenticationOptions, HttpMessageHandler> real = ReceivedInvoiceTls.Connector;
        var made = new List<SslClientAuthenticationOptions>();
        ReceivedInvoiceTls.Connector = tls =>
        {
            made.Add(tls);
            return (connector ?? real)(tls);
        };
        try
        {
            await run().ConfigureAwait(true);
            return made;
        }
        finally
        {
            ReceivedInvoiceTls.Connector = real;
        }
    }

    // ---- the TLS

    [Fact]
    public async Task RefusesServersOfAnotherRootAddressOrPurpose()
    {
        Issued[] wrong =
        [
            Issued.Root("Another CA").Server("127.0.0.1"),
            ReceivedInvoiceCases.ServerRoot.Server("127.0.0.2"),
            ReceivedInvoiceCases.ServerRoot.Server("127.0.0.1", ClientPurpose),
        ];
        foreach (Issued own in wrong)
        {
            using var other = new ReceivedInvoiceServer(own);
            IsNetwork(await FailureAsync(other.BaseUrl).ConfigureAwait(true));
            Assert.Empty(other.Seen);
        }

        using var good = new ReceivedInvoiceServer(ReceivedInvoiceCases.ServerRoot.Server("127.0.0.1", ServerPurpose));
        good.Serve(200, "", Answer);
        await CallAsync(good.BaseUrl).ConfigureAwait(true);
    }

    /// <summary>The real addresses use the roots of the platform, which do not have the one of the server.</summary>
    [Fact]
    public async Task TrustsThePlatformWithNoRootOfItsOwn()
    {
        using var tls = new ReceivedInvoiceTls("fn");
        X509Certificate2[] chain = tls.CertificatesOf("certificatePem", "receivedInvoice.R2", ReceivedInvoiceCases.Company.CertificatePem);
        SslClientAuthenticationOptions platform = await tls.OptionsOfAsync(chain, ReceivedInvoiceCases.Company.Key, [], CancellationToken.None).ConfigureAwait(true);
        using var transport = new OneTryHandler { Tls = platform };
        using var http = new HttpClient(transport);
        Client client = Http.ClientOf("fn", _server.BaseUrl, null);
        IsNetwork(await ReceivedInvoiceCases.RefusedAsync(() => Http.SendAsync(http, client, "/", CancellationToken.None, secret: true)).ConfigureAwait(true));
        Assert.Empty(_server.Seen);
        Assert.Equal(X509ChainTrustMode.System, platform.CertificateChainPolicy!.TrustMode);
        Assert.True(platform.CertificateChainPolicy.DisableCertificateDownloads);
    }

    /// <summary>This server names an authority that the chain does not have.</summary>
    [Fact]
    public async Task ShowsTheWholeChainToAnyServer()
    {
        using var other = new ReceivedInvoiceServer(ReceivedInvoiceCases.Server, ReceivedInvoiceCases.ServerRoot);
        other.Serve(200, "", Answer);
        await CallAsync(other.BaseUrl).ConfigureAwait(true);
        Assert.Equal(CompanyChain, Assert.Single(other.Seen).Client);
    }

    /// <summary>The certificate says where its issuer is, and .NET would ask there for what the chain lacks.</summary>
    [Fact]
    public async Task DownloadsNoCertificate()
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        Issued own = ReceivedInvoiceCases.Middle.Company("OUTRA", issuerUrl: $"http://{listener.LocalEndpoint}/ca.cer");
        var change = new JsonObject { ["certificatePem"] = own.CertificatePem, ["privateKeyPem"] = own.KeyPem };
        await WithAsync(_ => new Script(Script.Reply(200, Answer)), () => CallAsync(_server.BaseUrl, change)).ConfigureAwait(true);
        Assert.False(listener.Pending());
    }

    /// <summary>As a server does that reads the path first: a renegotiation of TLS 1.2, or the authentication after the handshake of TLS 1.3.</summary>
    [Theory]
    [InlineData("Tls12")]
    [InlineData("Tls13")]
    public async Task ShowsTheCertificateToServersThatAskAfterTheRequest(string version)
    {
        using var other = new ReceivedInvoiceServer(ReceivedInvoiceCases.Server, version: Enum.Parse<SslProtocols>(version), late: true);
        other.Serve(200, "", Answer);
        await CallAsync(other.BaseUrl).ConfigureAwait(true);
        Assert.Equal(CompanyChain, Assert.Single(other.Seen).Client);
    }

    /// <summary>As in ICP-Brasil, the certificate may be for clients only.</summary>
    [Fact]
    public async Task TakesEachKindOfKey()
    {
        using var rsa = RSA.Create(2048);
        using var p384 = ECDsa.Create(ECCurve.NamedCurves.nistP384);
        using var p521 = ECDsa.Create(ECCurve.NamedCurves.nistP521);
        (AsymmetricAlgorithm Key, string Pem)[] keys =
        [
            (rsa, rsa.ExportPkcs8PrivateKeyPem()),
            (rsa, rsa.ExportRSAPrivateKeyPem()),
            (p384, p384.ExportPkcs8PrivateKeyPem()),
            (p521, p521.ExportECPrivateKeyPem()),
        ];
        foreach ((AsymmetricAlgorithm key, string pem) in keys)
        {
            _server.Seen.Clear();
            Issued own = ReceivedInvoiceCases.Root.Company("OUTRA", key, ClientPurpose);
            await CallAsync(_server.BaseUrl, new JsonObject { ["certificatePem"] = own.CertificatePem, ["privateKeyPem"] = pem }).ConfigureAwait(true);
            Assert.Equal([own.Certificate.Thumbprint], Assert.Single(_server.Seen).Client);
        }
    }

    /// <summary>An Ed25519 key, which the TLS of .NET does not take, with 32 bytes of chance.</summary>
    [Fact]
    public async Task RefusesKeysOfAnUnknownKind()
    {
        byte[] der = [.. Convert.FromHexString("302E020100300506032B657004220420"), .. RandomNumberGenerator.GetBytes(32)];
        string pem = PemEncoding.WriteString("PRIVATE KEY", der);
        BrasilInterfaceApiException error = await FailureAsync(_server.BaseUrl, new JsonObject { ["privateKeyPem"] = pem }).ConfigureAwait(true);
        Assert.Equal((ApiErrorKind.InvalidArgument, "privateKeyPem"), (error.Kind, error.Field));
    }

    /// <summary>Whatever .NET says of a damaged certificate, the caller gets the field (receivedInvoice.R1, R2).</summary>
    [Theory]
    [InlineData("certificatePem")]
    [InlineData("serverCaPem")]
    public async Task DamagedCertificatesNeverGiveAnotherError(string field)
    {
        bool own = field == "certificatePem";
        byte[] good = (own ? ReceivedInvoiceCases.Company : ReceivedInvoiceCases.ServerRoot).Certificate.RawData;
        int refused = 0;
        await WithAsync(_ => new Script(Script.Reply(200, Answer)), async () =>
        {
            for (int i = 0; i < good.Length; i++)
            {
                byte[] bad = [.. good];
                bad[i] ^= 0x15;
                var change = new JsonObject { [field] = PemEncoding.WriteString("CERTIFICATE", bad) };
                ReceivedInvoiceOptions? options = ReceivedInvoiceCases.OptionsOf("https://127.0.0.1:1/", own ? null : change);
                try
                {
                    await ReceivedInvoiceCases.CallAsync(List, own ? change : new JsonObject(), options).ConfigureAwait(true);
                }
                catch (BrasilInterfaceApiException e)
                {
                    refused++;
                    Assert.Equal(ApiErrorKind.InvalidArgument, e.Kind);
                    // A public key with another good point is one that the private key does not match.
                    Assert.True(e.Field == field || (own && e.Field == "privateKeyPem"), $"byte {i}: {e.Field}");
                }
            }
        }).ConfigureAwait(true);
        Assert.True(refused > 50, $"refused {refused}");
    }

    /// <summary>The last byte of the public key is another one, so its point is not on the curve. The key is not to blame.</summary>
    [Fact]
    public async Task ADamagedPublicKeyIsOfTheCertificate()
    {
        string point = Convert.ToHexString(ReceivedInvoiceCases.Company.Certificate.PublicKey.EncodedKeyValue.RawData);
        string other = point[^1] == '0' ? "1" : "0";
        var change = new JsonObject { ["certificatePem"] = ReceivedInvoiceCases.Company.DamagedPem(point, point[..^1] + other) };
        BrasilInterfaceApiException error = await FailureAsync(_server.BaseUrl, change).ConfigureAwait(true);
        Assert.Equal((ApiErrorKind.InvalidArgument, "certificatePem"), (error.Kind, error.Field));
    }

    /// <summary>On Windows and macOS .NET would write the key or the chain to a store or a file, so nothing is tried there (receivedInvoice.R10).</summary>
    [Fact]
    public async Task StopsWhereTheTlsTakesNoKeyInMemory()
    {
        bool usual = ReceivedInvoiceTls.TakesKeyInMemory;
        ReceivedInvoiceTls.TakesKeyInMemory = false;
        try
        {
            BrasilInterfaceApiException error = await FailureAsync(_server.BaseUrl, new JsonObject { ["privateKeyPem"] = "never read" }).ConfigureAwait(true);
            IsNetwork(error);
            Assert.Contains("Windows", error.Message, StringComparison.Ordinal);
            Assert.Empty(_server.Seen);
        }
        finally
        {
            ReceivedInvoiceTls.TakesKeyInMemory = usual;
        }
    }

    /// <summary>No cache of .NET keeps the key: resumption is off, and the certificate is closed.</summary>
    [Fact]
    public async Task LetsTheKeyGoAfterEachCall()
    {
        List<SslClientAuthenticationOptions> made = await WithAsync(null, async () =>
        {
            await CallAsync(_server.BaseUrl).ConfigureAwait(true);
            _server.Reply = _ => Task.CompletedTask;
            await FailureAsync(_server.BaseUrl).ConfigureAwait(true);
        }).ConfigureAwait(true);
        Assert.Equal(2, made.Count);
        Assert.All(made, tls => Assert.False(tls.AllowTlsResume));
        Assert.All(made, tls => Assert.Equal(IntPtr.Zero, tls.ClientCertificateContext!.TargetCertificate.Handle));
    }

    // ---- the wire

    [Fact]
    public async Task SendsTheUserAgentAndItsOwnAccept()
    {
        ReceivedInvoiceOptions options = ReceivedInvoiceCases.OptionsOf(_server.BaseUrl)! with { UserAgent = "invented" };
        await ReceivedInvoiceCases.CallAsync(List, new JsonObject(), options).ConfigureAwait(true);
        Dictionary<string, string> headers = Assert.Single(_server.Seen).Headers;
        Assert.Equal(("invented", "text/xml"), (headers["user-agent"], headers["accept"]));
    }

    /// <summary>What HTTPS_PROXY sets when the process starts.</summary>
    [Fact]
    public async Task TakesNoProxy()
    {
        IWebProxy usual = HttpClient.DefaultProxy;
        HttpClient.DefaultProxy = new DeadProxy();
        try
        {
            await CallAsync(_server.BaseUrl).ConfigureAwait(true);
        }
        finally
        {
            HttpClient.DefaultProxy = usual;
        }

        Assert.Single(_server.Seen);
    }

    private sealed class DeadProxy : IWebProxy
    {
        public ICredentials? Credentials { get; set; }

        public Uri GetProxy(Uri destination) => new("http://127.0.0.1:9/");

        public bool IsBypassed(Uri host) => false;
    }

    [Theory]
    [InlineData("")]
    [InlineData("HTTP/1.1 bad")]
    [InlineData(Head + "content-length: 99999\r\n\r\n")]
    public async Task ClosedConnectionsAndCutRepliesAreNetworkWithOneRequest(string start)
    {
        ArgumentNullException.ThrowIfNull(start);
        byte[] sent = Encoding.UTF8.GetBytes(start.Length == 0 ? "" : start + Answer);
        _server.Reply = async stream => await stream.WriteAsync(sent).ConfigureAwait(false);
        IsNetwork(await FailureAsync(_server.BaseUrl).ConfigureAwait(true));
        Assert.Single(_server.Seen);
    }

    [Fact]
    public async Task RepliesThatAreNotUtf8AreUpstream()
    {
        byte[] body = Encoding.Latin1.GetBytes(Answer.Replace("motive", "motive é", StringComparison.Ordinal));
        _server.Reply = async stream => await stream.WriteAsync((byte[])[.. Encoding.UTF8.GetBytes($"{Head}content-length: {body.Length}\r\n\r\n"), .. body]).ConfigureAwait(false);
        BrasilInterfaceApiException error = await FailureAsync(_server.BaseUrl).ConfigureAwait(true);
        Assert.Equal((ApiErrorKind.Upstream, "C-ERR-2"), (error.Kind, error.Rule));
    }

    /// <summary>The reply is read up to 16 MiB, not to its end or the time limit (receivedInvoice.R4).</summary>
    [Fact]
    public async Task StopsReadingAtTheLimit()
    {
        int sent = 0;
        _server.Reply = async stream =>
        {
            await stream.WriteAsync(Encoding.UTF8.GetBytes(Head + "transfer-encoding: chunked\r\n\r\n")).ConfigureAwait(false);
            byte[] chunk = Encoding.UTF8.GetBytes($"100000\r\n{new string(' ', Http.Mebibyte)}\r\n");
            for (; sent < 64; sent++)
            {
                await stream.WriteAsync(chunk).ConfigureAwait(false);
            }
        };
        BrasilInterfaceApiException error = await FailureAsync(_server.BaseUrl).ConfigureAwait(true);
        Assert.Equal((ApiErrorKind.Upstream, "C-ERR-2"), (error.Kind, error.Rule));
        Assert.Contains("16 MiB", error.Message, StringComparison.Ordinal);
        // What the sockets hold comes on top of the 16.
        Assert.True(sent < 32, $"{sent} MiB");
    }

    [Theory]
    [InlineData("")]
    [InlineData(Head + "content-length: 1000\r\n\r\n")]
    public async Task TheTimeLimitIsForTheWholeReply(string start)
    {
        using var done = new CancellationTokenSource();
        _server.Reply = async stream =>
        {
            await stream.WriteAsync(Encoding.UTF8.GetBytes(start)).ConfigureAwait(false);
            while (!done.IsCancellationRequested)
            {
                await Task.Delay(50).ConfigureAwait(false);
                await stream.WriteAsync(Encoding.UTF8.GetBytes(start.Length == 0 ? "" : " ")).ConfigureAwait(false);
            }
        };
        var clock = Stopwatch.StartNew();
        BrasilInterfaceApiException error = await FailureAsync(_server.BaseUrl, timeout: TimeSpan.FromMilliseconds(500)).ConfigureAwait(true);
        await done.CancelAsync().ConfigureAwait(true);
        Assert.Equal(ApiErrorKind.Timeout, error.Kind);
        Assert.InRange(clock.Elapsed, TimeSpan.FromMilliseconds(450), TimeSpan.FromSeconds(5));
        Assert.Single(_server.Seen);
    }

    /// <summary>The caller's own cancellation is no error of ours.</summary>
    [Fact]
    public async Task ACancelledCallSendsNothing()
    {
        using var cancelled = new CancellationTokenSource();
        await cancelled.CancelAsync().ConfigureAwait(true);
        var request = new ListSinceRequest { CertificatePem = ReceivedInvoiceCases.Company.CertificatePem, PrivateKeyPem = ReceivedInvoiceCases.Company.KeyPem, TaxId = "12ABC34501DE35" };
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => ReceivedInvoice.ListSinceAsync(request, ReceivedInvoiceCases.OptionsOf(_server.BaseUrl), cancelled.Token)).ConfigureAwait(true);
        Assert.Empty(_server.Seen);
    }

    // ---- what stays hidden (receivedInvoice.R10)

    [Fact]
    public async Task WritesNoLog()
    {
        TextWriter[] usual = [Console.Out, Console.Error];
        using var shown = new StringWriter();
        Console.SetOut(shown);
        Console.SetError(shown);
        try
        {
            await CallAsync(_server.BaseUrl).ConfigureAwait(true);
            _server.Serve(200, "", "<not XML 12ABC34501DE35");
            await FailureAsync(_server.BaseUrl).ConfigureAwait(true);
        }
        finally
        {
            Console.SetOut(usual[0]);
            Console.SetError(usual[1]);
        }

        Assert.Equal("", shown.ToString());
    }

    [Fact]
    public void RequestsShowNothingSecret()
    {
        const string secret = "secret";
        ReceivedInvoiceRequest[] requests =
        [
            new ListSinceRequest { CertificatePem = secret, PrivateKeyPem = secret, TaxId = secret, AfterNsu = secret, StateCode = "35" },
            new GetByNsuRequest { CertificatePem = secret, PrivateKeyPem = secret, TaxId = secret, Nsu = secret, StateCode = "35" },
            new GetByKeyRequest { CertificatePem = secret, PrivateKeyPem = secret, TaxId = secret, Key = secret, StateCode = "35" },
        ];
        Assert.All(requests, request => Assert.Equal($"{request.GetType().Name} {{ Environment = , StateCode = 35 }}", request.ToString()));
    }

    // ---- the arguments and the reply

    /// <summary>Without options they ask the real service, so nothing is sent: the transport is another one.</summary>
    [Fact]
    public async Task WithoutOptionsTheyUseTheRealAddress()
    {
        var hosts = new List<string>();
        await WithAsync(
            _ => new Script((request, token) =>
            {
                hosts.Add(request.RequestUri!.Host);
                return Script.Reply(200, Answer)(request, token);
            }),
            async () =>
            {
                foreach (string fn in new[] { List, "getByNsu", "getByKey" })
                {
                    await ReceivedInvoiceCases.CallAsync(fn, new JsonObject(), null).ConfigureAwait(true);
                }
            }).ConfigureAwait(true);
        Assert.Equal(Enumerable.Repeat("www1.nfe.fazenda.gov.br", 3), hosts);
    }

    [Theory]
    [InlineData("certificatePem")]
    [InlineData("privateKeyPem")]
    [InlineData("taxId")]
    public async Task RequiredFieldsCannotBeNull(string field)
    {
        BrasilInterfaceApiException error = await FailureAsync(_server.BaseUrl, new JsonObject { [field] = null }).ConfigureAwait(true);
        Assert.Equal(field, error.Field);
        Assert.Empty(_server.Seen);
    }

    /// <summary>A text of spaces is a value, given as sent (receivedInvoice.R9).</summary>
    [Fact]
    public async Task KeepsATextOfSpaces()
    {
        string name = XElement.Parse((string)ReceivedInvoiceCases.All["texts"]!["invoiceSummary"]!).Elements().Single(each => each.Name.LocalName == "xNome").ToString(SaveOptions.DisableFormatting);
        string sent = name[(name.IndexOf('>', StringComparison.Ordinal) + 1)..name.LastIndexOf('<')];
        var document = new JsonObject { ["text"] = "invoiceSummary", ["replace"] = new JsonArray(new JsonArray(sent, " ")) };
        ReceivedInvoiceCases.Serve(_server, new JsonObject { ["text"] = "page", ["documents"] = new JsonArray(document) });
        var page = (ReceivedInvoicePage)(await CallAsync(_server.BaseUrl).ConfigureAwait(true))!;
        Assert.Equal(" ", Assert.Single(page.Documents).Invoice!.IssuerName);
    }

    /// <summary>The depth counts elements, not the text in the last one (receivedInvoice.R5).</summary>
    [Fact]
    public void ReadsTextInsideNinetyNineOthers()
    {
        static string Nested(int depth, string text) => string.Concat(Enumerable.Repeat("<x>", depth)) + text + string.Concat(Enumerable.Repeat("</x>", depth));
        Assert.NotNull(Xml.RootOf(Nested(100, "text"), 1000));
        Assert.Null(Xml.RootOf(Nested(101, ""), 1000));
    }

    /// <summary>Spaces and comments between the elements do not count (receivedInvoice.R5).</summary>
    [Fact]
    public async Task ReadsRepliesWithSpacesBetweenTheElements()
    {
        _server.Serve(200, "", Answer.Replace("><", ">\n  <!-- x --><", StringComparison.Ordinal));
        var page = (ReceivedInvoicePage)(await CallAsync(_server.BaseUrl).ConfigureAwait(true))!;
        Assert.Empty(page.Documents);
        Assert.Equal(("000000000000007", "000000000000007", false), (page.LastNsu, page.MaxNsu, page.HasMore));
    }
}
