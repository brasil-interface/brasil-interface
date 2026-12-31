using System.Collections.Concurrent;
using System.Globalization;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.IdentityModel.Tokens;

namespace BrasilInterface.Apis.Tests;

/// <summary>A gov.br login server on 127.0.0.1 that sends the replies a test sets. Every person, client, code and key is invented, and the keys are new in each run.</summary>
internal sealed class GovbrServer : IDisposable
{
    internal const string ClientId = "test-client.example";
    internal const string Cpf = "00000000191";
    internal static readonly RSA Key = RSA.Create(2048);
    internal static readonly RSA Other = RSA.Create(2048);
    private readonly TcpListener _listener = new(IPAddress.Loopback, 0);

    internal GovbrServer()
    {
        _listener.Start();
        Issuer = $"http://127.0.0.1:{((IPEndPoint)_listener.LocalEndpoint).Port}/";
        Keys(Jwk(Key));
        Serve(Signed(Claims()));
        _ = Task.Run(AcceptAsync);
    }

    internal string Issuer { get; }

    /// <summary>Each request as it came: its first line, its headers and its body.</summary>
    internal ConcurrentQueue<string> Requests { get; } = [];

    internal (int Status, string Body, string Headers) TokenReply { get; set; }

    internal (int Status, string Body, string Headers) JwkReply { get; set; }

    /// <summary>When set, the whole reply as it goes on the wire.</summary>
    internal string? Raw { get; set; }

    internal static long Now => DateTimeOffset.UtcNow.ToUnixTimeSeconds();

    public void Dispose() => _listener.Dispose();

    internal void Serve(string token) =>
        TokenReply = (200, new JsonObject { ["access_token"] = "invented", ["id_token"] = token }.ToJsonString(), "");

    internal void Keys(params JsonObject[] keys) =>
        JwkReply = (200, new JsonObject { ["keys"] = new JsonArray(keys) }.ToJsonString(), "");

    internal static JsonObject Jwk(RSA key)
    {
        RSAParameters parameters = key.ExportParameters(includePrivateParameters: false);
        return new JsonObject
        {
            ["kty"] = "RSA",
            ["n"] = Base64UrlEncoder.Encode(parameters.Modulus),
            ["e"] = Base64UrlEncoder.Encode(parameters.Exponent),
            ["kid"] = "rsa1",
            ["use"] = "sig",
            ["alg"] = "RS256",
        };
    }

    /// <summary>Good claims with the changes given as JSON text. A change to null text takes the claim out.</summary>
    internal string Claims(params (string Name, string? Json)[] changes)
    {
        string exp = (Now + 60).ToString(CultureInfo.InvariantCulture);
        return Changed($$"""{"iss":"{{Issuer}}","aud":"{{ClientId}}","sub":"{{Cpf}}","nonce":"nonce-1","exp":{{exp}}}""", changes);
    }

    internal static string Header(params (string Name, string? Json)[] changes) => Changed("""{"alg":"RS256","kid":"rsa1"}""", changes);

    internal static string Signed(string claims, string? header = null, RSA? key = null)
    {
        string input = $"{Base64UrlEncoder.Encode(header ?? Header())}.{Base64UrlEncoder.Encode(claims)}";
        byte[] signature = (key ?? Key).SignData(Encoding.ASCII.GetBytes(input), HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        return $"{input}.{Base64UrlEncoder.Encode(signature)}";
    }

    private static string Changed(string json, (string Name, string? Json)[] changes)
    {
        var parts = JsonDocument.Parse(json).RootElement.EnumerateObject().ToDictionary(field => field.Name, field => (string?)field.Value.GetRawText());
        foreach ((string name, string? value) in changes)
        {
            parts[name] = value;
        }

        return "{" + string.Join(',', parts.Where(part => part.Value is not null).Select(part => $"\"{part.Key}\":{part.Value}")) + "}";
    }

    private async Task AcceptAsync()
    {
        try
        {
            while (true)
            {
                using TcpClient peer = await _listener.AcceptTcpClientAsync().ConfigureAwait(false);
                await AnswerAsync(peer.GetStream()).ConfigureAwait(false);
            }
        }
        catch (Exception e) when (e is ObjectDisposedException or InvalidOperationException or SocketException)
        {
            // The listener is stopped when the test ends.
        }
    }

    private async Task AnswerAsync(NetworkStream stream)
    {
        try
        {
            string request = await ReadAsync(stream).ConfigureAwait(false);
            Requests.Enqueue(request);
            (int status, string body, string headers) = request.StartsWith("GET /jwk ", StringComparison.Ordinal) ? JwkReply : TokenReply;
            string reply = Raw ?? $"HTTP/1.1 {status} X\r\nContent-Length: {Encoding.UTF8.GetByteCount(body)}\r\nConnection: close\r\n{headers}\r\n{body}";
            await stream.WriteAsync(Encoding.UTF8.GetBytes(reply)).ConfigureAwait(false);
        }
        catch (IOException)
        {
            // The client stopped reading at the limit and closed the socket.
        }
    }

    private static async Task<string> ReadAsync(NetworkStream stream)
    {
        var chunk = new byte[4096];
        string text = "";
        while (true)
        {
            int read = await stream.ReadAsync(chunk).ConfigureAwait(false);
            text += Encoding.ASCII.GetString(chunk, 0, read);
            string[] parts = text.Split("\r\n\r\n", 2);
            string? length = parts[0].Split("\r\n").FirstOrDefault(line => line.StartsWith("Content-Length: ", StringComparison.Ordinal))?[16..];
            if (read == 0 || (parts.Length == 2 && parts[1].Length >= int.Parse(length ?? "0", CultureInfo.InvariantCulture)))
            {
                return text;
            }
        }
    }
}
