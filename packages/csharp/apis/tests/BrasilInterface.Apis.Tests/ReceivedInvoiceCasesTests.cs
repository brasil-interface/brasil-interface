using System.Net.Security;
using System.Text.Json.Nodes;
using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>The cases of receivedInvoice that every language must answer alike.</summary>
public sealed class ReceivedInvoiceCasesTests : IDisposable
{
    private static readonly JsonObject Empty = new() { ["text"] = "empty" };
    private readonly ReceivedInvoiceServer _server = new(ReceivedInvoiceCases.Server);

    public static TheoryData<string> Arguments => [.. ReceivedInvoiceCases.Of("arguments").Select(each => (string)each["id"]!)];

    public static TheoryData<string> Addresses => [.. ReceivedInvoiceCases.Of("addresses").Select(each => (string)each["id"]!)];

    public static TheoryData<string, string> Replies
    {
        get
        {
            var all = new TheoryData<string, string>();
            foreach (JsonObject each in ReceivedInvoiceCases.Of("replies"))
            {
                foreach ((string fn, _) in each["expect"]!.AsObject())
                {
                    all.Add((string)each["id"]!, fn);
                }
            }

            return all;
        }
    }

    public void Dispose() => _server.Dispose();

    [Theory]
    [MemberData(nameof(Arguments))]
    public async Task BadArgumentsStopBeforeTheRequestAndGoodOnesSendThisOne(string id)
    {
        JsonObject each = ReceivedInvoiceCases.Find("arguments", id);
        ReceivedInvoiceCases.Serve(_server, Empty);
        ReceivedInvoiceOptions? options = ReceivedInvoiceCases.OptionsOf(_server.BaseUrl, each["options"]);
        Task<object?> Call() => ReceivedInvoiceCases.CallAsync((string)each["fn"]!, each["request"], options);
        if (each["expect"]!["error"] is { } error)
        {
            ReceivedInvoiceCases.CheckError(error, await ReceivedInvoiceCases.RefusedAsync(Call).ConfigureAwait(true));
            Assert.Empty(_server.Seen);
            return;
        }

        await Call().ConfigureAwait(true);
        ReceivedInvoiceServer.Request seen = Assert.Single(_server.Seen);
        JsonNode wire = ReceivedInvoiceCases.All["request"]!;
        Assert.All(wire["headers"]!.AsObject(), header => Assert.Equal((string?)header.Value, seen.Headers[header.Key]));
        Assert.Equal($"{wire["method"]} {wire["path"]} HTTP/1.1", seen.First);
        Assert.Equal(((string)wire["body"]!).Replace("{content}", (string?)each["expect"]!["sends"], StringComparison.Ordinal), seen.Body);
        Assert.Equal(ReceivedInvoiceCases.Company.Certificate.Thumbprint, seen.Client[0]);
    }

    /// <summary>Nothing is sent: the transport is another one here, so a broken check reaches no address.</summary>
    [Theory]
    [MemberData(nameof(Addresses))]
    public async Task TheAddressIsOneOfTheList(string id)
    {
        JsonObject each = ReceivedInvoiceCases.Find("addresses", id);
        using var script = new Script(Script.Reply(200, ReceivedInvoiceCases.RecipeText(Empty)));
        Func<SslClientAuthenticationOptions, HttpMessageHandler> real = ReceivedInvoiceTls.Connector;
        ReceivedInvoiceTls.Connector = _ => script;
        try
        {
            ReceivedInvoiceOptions? options = ReceivedInvoiceCases.OptionsOf(null, each["options"]);
            Task<object?> Call() => ReceivedInvoiceCases.CallAsync("listSince", each["request"], options);
            JsonNode? error = each["expect"]!["error"];
            if (options is null)
            {
                Assert.Equal("baseUrl", (string?)error!["field"]); // the Uri of .NET refuses it before us
            }
            else if (error is not null)
            {
                ReceivedInvoiceCases.CheckError(error, await ReceivedInvoiceCases.RefusedAsync(Call).ConfigureAwait(true));
                Assert.Empty(script.Uris);
            }
            else
            {
                await Call().ConfigureAwait(true);
                Assert.Equal([(string)each["expect"]!["url"]!], script.Uris);
            }
        }
        finally
        {
            ReceivedInvoiceTls.Connector = real;
        }
    }

    [Theory]
    [MemberData(nameof(Replies))]
    public async Task EachReplyGivesThisWithOneRequest(string id, string fn)
    {
        JsonObject each = ReceivedInvoiceCases.Find("replies", id);
        JsonObject reply = each["reply"]!.AsObject();
        ReceivedInvoiceCases.Serve(_server, reply);
        JsonNode expected = each["expect"]![fn]!;
        Task<object?> Call() => ReceivedInvoiceCases.CallAsync(fn, each["request"] ?? new JsonObject(), ReceivedInvoiceCases.OptionsOf(_server.BaseUrl));
        if (expected["error"] is { } error)
        {
            ReceivedInvoiceCases.CheckError(error, await ReceivedInvoiceCases.RefusedAsync(Call).ConfigureAwait(true));
        }
        else
        {
            ReceivedInvoiceCases.CheckResult(expected["returns"], await Call().ConfigureAwait(true), reply);
        }

        Assert.Single(_server.Seen);
    }
}
