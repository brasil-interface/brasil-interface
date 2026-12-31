using System.Diagnostics;
using System.Net.Security;
using System.Security.Authentication;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>Damaged certificates and keys, and a server of an old TLS (receivedInvoice.R1, R2).</summary>
public sealed class ReceivedInvoiceDamageTests
{
    private const string List = "listSince";
    private const string Child = "RECEIVED_INVOICE_OLD_TLS";
    private static readonly string Answer = ReceivedInvoiceCases.RecipeText(new JsonObject { ["text"] = "empty" });

    /// <summary>Whatever .NET says of a damaged text, the caller gets invalid_argument, or the damage does not matter. Nothing is sent.</summary>
    [Theory]
    [InlineData("certificatePem")]
    [InlineData("privateKeyPem")]
    [InlineData("serverCaPem")]
    public async Task RandomDamageNeverGivesAnotherError(string field)
    {
        ArgumentNullException.ThrowIfNull(field);
        using var rsa = RSA.Create(2048);
        Issued[] companies = [ReceivedInvoiceCases.Company, ReceivedInvoiceCases.Middle.Company("OUTRA", rsa)];
        Func<SslClientAuthenticationOptions, HttpMessageHandler> real = ReceivedInvoiceTls.Connector;
        ReceivedInvoiceTls.Connector = _ => new Script(Script.Reply(200, Answer));
        int refused = 0;
        try
        {
            for (int round = 0; round < 1000; round++)
            {
                Issued own = companies[round % 2];
                byte[] der = field switch
                {
                    "certificatePem" => [.. own.Certificate.RawData],
                    "privateKeyPem" => own.Key.ExportPkcs8PrivateKey(),
                    _ => [.. ReceivedInvoiceCases.ServerRoot.Certificate.RawData],
                };
                int at = RandomNumberGenerator.GetInt32(der.Length);
                byte value = (byte)RandomNumberGenerator.GetInt32(256);
                der[at] = value;
                var request = new JsonObject { ["certificatePem"] = own.CertificatePem, ["privateKeyPem"] = own.KeyPem };
                var options = new JsonObject();
                (field == "serverCaPem" ? options : request)[field] = PemEncoding.WriteString(field == "privateKeyPem" ? "PRIVATE KEY" : "CERTIFICATE", der);
                Exception? error = await Record.ExceptionAsync(() => ReceivedInvoiceCases.CallAsync(List, request, ReceivedInvoiceCases.OptionsOf("https://127.0.0.1:1/", options))).ConfigureAwait(true);
                refused += error is null ? 0 : 1;
                Assert.True(error is null or BrasilInterfaceApiException { Kind: ApiErrorKind.InvalidArgument }, $"company {round % 2}, byte {at} = {value}: {error}");
            }
        }
        finally
        {
            ReceivedInvoiceTls.Connector = real;
        }

        Assert.InRange(refused, 100, 1000);
    }

    /// <summary>TLS 1.2 or later, also where the settings of OpenSSL allow less. It reads them when the process starts, so this test runs itself again in another one.</summary>
    [Fact]
    public async Task TakesNoOlderTlsWhateverTheMachineAllows()
    {
        if (Environment.GetEnvironmentVariable(Child) is null)
        {
            Assert.Equal(0, await RunAgainAsync().ConfigureAwait(true));
            return;
        }

        using var server = new ReceivedInvoiceServer(ReceivedInvoiceCases.Server, version: Enum.Parse<SslProtocols>("Tls11"));
        server.Serve(200, "", Answer);
        BrasilInterfaceApiException error = await ReceivedInvoiceCases.RefusedAsync(() => ReceivedInvoiceCases.CallAsync(List, new JsonObject(), ReceivedInvoiceCases.OptionsOf(server.BaseUrl))).ConfigureAwait(true);
        Assert.Equal((ApiErrorKind.Network, "C-ERR-2"), (error.Kind, error.Rule));
        Assert.Empty(server.Seen);
    }

    private static async Task<int> RunAgainAsync()
    {
        string settings = Path.GetTempFileName();
        try
        {
            await File.WriteAllTextAsync(settings, "openssl_conf = a\n[a]\nssl_conf = b\n[b]\nsystem_default = c\n[c]\nMinProtocol = TLSv1\nCipherString = ALL:@SECLEVEL=0\n", Encoding.ASCII).ConfigureAwait(true);
            var start = new ProcessStartInfo("dotnet", ["vstest", typeof(ReceivedInvoiceDamageTests).Assembly.Location, $"--Tests:{nameof(TakesNoOlderTlsWhateverTheMachineAllows)}"]) { RedirectStandardOutput = true };
            start.Environment["OPENSSL_CONF"] = settings;
            start.Environment[Child] = "1";
            using Process again = Process.Start(start)!;
            string shown = await again.StandardOutput.ReadToEndAsync().ConfigureAwait(true);
            await again.WaitForExitAsync().ConfigureAwait(true);
            Assert.Contains("Passed", shown, StringComparison.Ordinal);
            return again.ExitCode;
        }
        finally
        {
            File.Delete(settings);
        }
    }
}
