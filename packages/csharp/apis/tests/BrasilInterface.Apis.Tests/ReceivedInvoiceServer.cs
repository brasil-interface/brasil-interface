using System.Collections.Concurrent;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.Text;

namespace BrasilInterface.Apis.Tests;

/// <summary>An invented tax authority: HTTPS on 127.0.0.1. It takes any client certificate, and records it.</summary>
internal sealed class ReceivedInvoiceServer : IDisposable
{
    private readonly TcpListener _listener = new(IPAddress.Loopback, 0);
    private readonly SslStreamCertificateContext _own;
    private readonly SslProtocols _version;
    private readonly bool _late;

    /// <summary>With an authority, the server names it as the only one it wants. When late, it asks for the certificate only after the request.</summary>
    internal ReceivedInvoiceServer(Issued own, Issued? authority = null, SslProtocols version = SslProtocols.None, bool late = false)
    {
        SslCertificateTrust? trust = authority is null ? null : SslCertificateTrust.CreateForX509Collection([authority.Certificate], sendTrustInHandshake: true);
        _own = SslStreamCertificateContext.Create(own.Key is System.Security.Cryptography.ECDsa key ? own.Certificate.CopyWithPrivateKey(key) : own.Certificate, null, offline: true, trust);
        _version = version;
        _late = late;
        _listener.Start();
        BaseUrl = $"https://127.0.0.1:{((IPEndPoint)_listener.LocalEndpoint).Port}/";
        _ = Task.Run(AcceptAsync);
    }

    /// <summary>One request that came, with the certificates that came with it, the one of the client first.</summary>
    internal sealed record Request(string First, Dictionary<string, string> Headers, string Body, string[] Client);

    internal string BaseUrl { get; }

    internal ConcurrentQueue<Request> Seen { get; } = [];

    /// <summary>Writes a whole reply.</summary>
    internal Func<Stream, Task> Reply { get; set; } = _ => Task.CompletedTask;

    public void Dispose() => _listener.Dispose();

    /// <summary>Gives this status, these headers and this body to every request.</summary>
    internal void Serve(int status, string headers, string body)
    {
        byte[] bytes = Encoding.UTF8.GetBytes(body);
        // A 204 has no body and no length (RFC 9110, 8.6).
        string length = status == 204 ? "" : $"content-length: {bytes.Length}\r\n";
        byte[] head = Encoding.UTF8.GetBytes($"HTTP/1.1 {status} X\r\n{headers}{length}\r\n");
        Reply = async stream => await stream.WriteAsync(status == 204 ? head : [.. head, .. bytes]).ConfigureAwait(false);
    }

    private async Task AcceptAsync()
    {
        try
        {
            while (true)
            {
                TcpClient client = await _listener.AcceptTcpClientAsync().ConfigureAwait(false);
                _ = Task.Run(() => AnswerAsync(client));
            }
        }
        catch (Exception e) when (e is SocketException or ObjectDisposedException)
        {
            // Closed.
        }
    }

    private async Task AnswerAsync(TcpClient client)
    {
        string[] shown = [];
        using (client)
        {
            client.NoDelay = true;
            using var stream = new SslStream(client.GetStream());
            var options = new SslServerAuthenticationOptions
            {
                ServerCertificateContext = _own,
                ClientCertificateRequired = !_late,
                EnabledSslProtocols = _version,
                RemoteCertificateValidationCallback = (_, certificate, chain, _) =>
                {
                    shown = certificate is null ? [] : [certificate.GetCertHashString(), .. chain!.ChainPolicy.ExtraStore.Select(each => each.Thumbprint)];
                    return true;
                },
            };
            try
            {
                await stream.AuthenticateAsServerAsync(options).ConfigureAwait(false);
                (string first, Dictionary<string, string> headers, string body) = await ReadAsync(stream).ConfigureAwait(false);
                if (_late && OperatingSystem.IsLinux())
                {
                    await stream.NegotiateClientCertificateAsync().ConfigureAwait(false);
                }

                Seen.Enqueue(new Request(first, headers, body, shown));
                await Reply(stream).ConfigureAwait(false);
            }
            catch (Exception e) when (e is IOException or AuthenticationException or InvalidOperationException)
            {
                // Many tests cut the connection.
            }
        }
    }

    private static async Task<(string First, Dictionary<string, string> Headers, string Body)> ReadAsync(SslStream stream)
    {
        var bytes = new List<byte>();
        byte[] next = new byte[1];
        while (!(bytes.Count > 3 && bytes[^1] == '\n' && bytes[^3] == '\n'))
        {
            await stream.ReadExactlyAsync(next).ConfigureAwait(false);
            bytes.Add(next[0]);
        }

        string[] lines = Encoding.UTF8.GetString([.. bytes]).Split("\r\n", StringSplitOptions.RemoveEmptyEntries);
        var headers = lines.Skip(1).Select(line => line.Split(':', 2)).ToDictionary(pair => pair[0], pair => pair[1].Trim(), StringComparer.OrdinalIgnoreCase);
        byte[] body = new byte[int.Parse(headers["content-length"], System.Globalization.CultureInfo.InvariantCulture)];
        await stream.ReadExactlyAsync(body).ConfigureAwait(false);
        return (lines[0], headers, Encoding.UTF8.GetString(body));
    }
}
