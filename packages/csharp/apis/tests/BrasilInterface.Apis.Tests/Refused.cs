using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>What an error carries (C-ERR-3): the kind, the function, the field and the rule.</summary>
internal static class Refused
{
    /// <summary>An argument that is refused before any request.</summary>
    internal static async Task ArgumentAsync(string function, string field, string rule, Func<HttpClient, Task> call, ApiErrorKind kind = ApiErrorKind.InvalidArgument)
    {
        using var script = new Script();
        BrasilInterfaceApiException error = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => call(script.Http)).ConfigureAwait(true);
        Assert.Equal((kind, function, field, rule), (error.Kind, error.Function, error.Field, error.Rule));
        Assert.Empty(script.Uris);
    }

    /// <summary>A reply that is refused after one request.</summary>
    internal static async Task ReplyAsync(string function, string rule, int status, string body, Func<HttpClient, Task> call, ApiErrorKind kind = ApiErrorKind.Upstream)
    {
        using var script = new Script(Script.Reply(status, body));
        BrasilInterfaceApiException error = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => call(script.Http)).ConfigureAwait(true);
        Assert.Equal((kind, function, rule), (error.Kind, error.Function, error.Rule));
        Assert.Single(script.Uris);
    }

    /// <summary>HTTP 404, which names the error rule of the domain.</summary>
    internal static Task NotFoundAsync(string function, string rule, Func<HttpClient, Task> call) =>
        ReplyAsync(function, rule, 404, "{}", call, ApiErrorKind.NotFound);

    /// <summary>The URL of the one request a call sends, when the reply is this body.</summary>
    internal static async Task<string> UrlAsync(string body, Func<HttpClient, Task> call)
    {
        using var script = new Script(Script.Reply(200, body));
        await call(script.Http).ConfigureAwait(true);
        return Assert.Single(script.Uris);
    }
}
