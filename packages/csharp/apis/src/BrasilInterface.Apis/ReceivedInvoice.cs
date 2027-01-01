using System.Globalization;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml.Linq;

namespace BrasilInterface.Apis;

/// <summary>The invoices (NF-e) and events the tax authority keeps for a company (receivedInvoice.R1 to R10). They come from NFeDistribuicaoDFe, which needs the company's own ICP-Brasil certificate. On Linux only: elsewhere the TLS of .NET would write the key to a store or a file.</summary>
public static class ReceivedInvoice
{
    private const string Path = "/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx";
    private const string Production = "https://www1.nfe.fazenda.gov.br";
    private const string Test = "https://hom1.nfe.fazenda.gov.br";
    private const string AfterNsu = "afterNsu";
    private const string Key = "key";
    private const int MaxReply = 16 * Http.Mebibyte; // receivedInvoice.R4
    private const int MaxTags = 1000; // of a reply (receivedInvoice.R5)
    private const int PageSize = 50;
    private static readonly XNamespace Soap = "http://schemas.xmlsoap.org/soap/envelope/";
    private static readonly XNamespace Wsdl = "http://www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe";
    private static readonly string[] ComeOnce = ["ultNSU", "maxNSU", "loteDistDFeInt"];
    private static readonly char[] XmlSpaces = [' ', '\t', '\r', '\n'];
    private static readonly Regex FakeServer = new(@"\Ahttps://127\.0\.0\.1:[1-9][0-9]{0,4}/\z", RegexOptions.CultureInvariant);
    private static readonly Regex State = new(@"\A(?:1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])\z", RegexOptions.CultureInvariant);
    private static readonly Regex Nsu = new(@"\A[0-9]{1,15}\z", RegexOptions.CultureInvariant);
    private static readonly Regex Digits = new(@"\A[0-9]+\z", RegexOptions.CultureInvariant);
    private static readonly Regex Status = new(@"\A[0-9]{3}\z", RegexOptions.CultureInvariant);
    private static readonly Regex Auth = new(@"\A(?:28[0-6]|47[23]|593)\z", RegexOptions.CultureInvariant);
    private static readonly Regex BadKey = new(@"\A(?:236|61[4-9]|632|64[01]|65[34])\z", RegexOptions.CultureInvariant);

    /// <summary>The retDistDFeInt, its documents (none for 137 and 217), and the value asked for.</summary>
    private sealed record Answer(XElement Element, ReceivedDocument[] Documents, string Asked);

    /// <summary>One of the three queries: the argument it is about, its check and its element.</summary>
    private sealed record Query<T>(string Field, Func<T, string> Check, string Xml);

    /// <summary>
    /// The next documents after an NSU, at most 50. Keep LastNsu and send it as the next AfterNsu.
    /// When HasMore is false, wait one hour: a call before that, or out of order, blocks the CNPJ for one hour, and each call during the block starts the hour again.
    /// After 60 days without a call for a CPF or a base CNPJ (its first 8 characters) the service stops giving it NSU, and what comes until the next call never gets one (receivedInvoice.R7).
    /// </summary>
    public static async Task<ReceivedInvoicePage> ListSinceAsync(ListSinceRequest request, ReceivedInvoiceOptions? options = null, CancellationToken cancellationToken = default)
    {
        const string fn = "receivedInvoice.listSince";
        var query = new Query<ListSinceRequest>(AfterNsu, given => NsuOf(fn, AfterNsu, given.AfterNsu ?? "0"), "<distNSU><ultNSU>{0}</ultNSU></distNSU>");
        Answer answer = await AskAsync(fn, request, options, query, cancellationToken).ConfigureAwait(false);
        string lastNsu = ReplyNsu(fn, answer.Element, "ultNSU");
        string maxNsu = ReplyNsu(fn, answer.Element, "maxNSU");
        // Only a 138 has documents: after a 137 the caller waits, whatever its numbers.
        bool hasMore = answer.Documents.Length > 0 && NumberOf(lastNsu) < NumberOf(maxNsu);
        return new ReceivedInvoicePage(answer.Documents, lastNsu, maxNsu, hasMore);
    }

    /// <summary>The document of one NSU, or null. The service allows 20 calls an hour: count the ones of GetByNsuAsync and GetByKeyAsync together (receivedInvoice.R7).</summary>
    public static async Task<ReceivedDocument?> GetByNsuAsync(GetByNsuRequest request, ReceivedInvoiceOptions? options = null, CancellationToken cancellationToken = default)
    {
        const string fn = "receivedInvoice.getByNsu";
        var query = new Query<GetByNsuRequest>("nsu", given => NsuOf(fn, "nsu", given.Nsu), "<consNSU><NSU>{0}</NSU></consNSU>");
        Answer answer = await AskAsync(fn, request, options, query, cancellationToken).ConfigureAwait(false);
        ReceivedDocument? document = answer.Documents.FirstOrDefault();
        return document?.Nsu is null || SameNumber(document.Nsu, answer.Asked) ? document : throw BadShape(fn);
    }

    /// <summary>The invoice of one key, or null. The service allows 20 calls an hour: count the ones of GetByNsuAsync and GetByKeyAsync together (receivedInvoice.R7).</summary>
    public static async Task<ReceivedDocument?> GetByKeyAsync(GetByKeyRequest request, ReceivedInvoiceOptions? options = null, CancellationToken cancellationToken = default)
    {
        const string fn = "receivedInvoice.getByKey";
        var query = new Query<GetByKeyRequest>(Key, given => KeyOf(fn, given.Key), "<consChNFe><chNFe>{0}</chNFe></consChNFe>");
        Answer answer = await AskAsync(fn, request, options, query, cancellationToken).ConfigureAwait(false);
        ReceivedDocument? document = answer.Documents.FirstOrDefault();
        return document?.Key is null || document.Key == answer.Asked ? document : throw BadShape(fn);
    }

    /// <summary>Checks the options and then the fields, in their order, sends one query and reads the reply (receivedInvoice.R1 to R6).</summary>
    private static async Task<Answer> AskAsync<T>(string fn, T? request, ReceivedInvoiceOptions? options, Query<T> query, CancellationToken cancellationToken)
        where T : ReceivedInvoiceRequest
    {
        using var tls = new ReceivedInvoiceTls(fn);
        Client client = Http.ClientOf(fn, Production, options);
        X509Certificate2[] roots = RootsOf(fn, tls, options);
        if (request is null)
        {
            throw BadArgument(fn, "request", "R3", "must not be null");
        }

        X509Certificate2[] chain = tls.CertificatesOf("certificatePem", "receivedInvoice.R2", request.CertificatePem);
        AsymmetricAlgorithm key = tls.PrivateKeyOf(request.PrivateKeyPem);
        string company = TaxIdXml(fn, request.TaxId);
        string asked = query.Check(request);
        (string root, char code) = EnvironmentOf(fn, request.Environment);
        string state = StateXml(fn, request.StateCode);
        // These need two fields, so they come after all of them (C-SIG-12).
        var shown = await tls.OptionsOfAsync(chain, key, roots, cancellationToken).ConfigureAwait(false);
        // Every value here has passed a pattern of digits and capital letters: none needs an escape.
        string body = $"<?xml version=\"1.0\" encoding=\"utf-8\"?><soap:Envelope xmlns:soap=\"{Soap}\"><soap:Body><nfeDistDFeInteresse xmlns=\"{Wsdl}\"><nfeDadosMsg>"
            + $"<distDFeInt xmlns=\"{ReceivedInvoiceDocument.Nfe}\" versao=\"1.01\"><tpAmb>{code}</tpAmb>{state}{company}{query.Xml.Replace("{0}", asked, StringComparison.Ordinal)}</distDFeInt>"
            + "</nfeDadosMsg></nfeDistDFeInteresse></soap:Body></soap:Envelope>";
        using var content = new StringContent(body, Encoding.UTF8, new MediaTypeHeaderValue("text/xml", "utf-8"));
        // SOAP 1.1, section 6.1.1, wants this header.
        content.Headers.TryAddWithoutValidation("SOAPAction", $"\"{Wsdl}/nfeDistDFeInteresse\"");
        using var http = new HttpClient(ReceivedInvoiceTls.Connector(shown)) { Timeout = Timeout.InfiniteTimeSpan };
        Client asking = roots.Length > 0 ? client : client with { BaseUrl = root };
        Reply reply = await Http.SendAsync(http, asking, Path, cancellationToken, MaxReply, content, secret: true, accept: "text/xml").ConfigureAwait(false);
        return reply.Status == 200 ? Read(fn, query.Field, asked, reply.Text) : throw Upstream(fn, $"HTTP {reply.Status}");
    }

    /// <summary>The roots of the fake server, or none without baseUrl. An address out of the closed list is invalid_argument (receivedInvoice.R1).</summary>
    private static X509Certificate2[] RootsOf(string fn, ReceivedInvoiceTls tls, ReceivedInvoiceOptions? options)
    {
        if (options?.BaseUrl is { } baseUrl && !FakeServer.IsMatch(baseUrl.OriginalString))
        {
            throw BadArgument(fn, "baseUrl", "R1", "must be https://127.0.0.1:<port>/");
        }

        if (options?.BaseUrl is null != options?.ServerCaPem is null)
        {
            throw BadArgument(fn, "serverCaPem", "R1", "and baseUrl go together");
        }

        return options?.ServerCaPem is { } pem ? tls.CertificatesOf("serverCaPem", "receivedInvoice.R1", pem) : [];
    }

    /// <summary>The address and the code of an environment (receivedInvoice.R1).</summary>
    private static (string Root, char Code) EnvironmentOf(string fn, ReceivedInvoiceEnvironment? environment) => environment switch
    {
        null or ReceivedInvoiceEnvironment.Production => (Production, '1'),
        ReceivedInvoiceEnvironment.Test => (Test, '2'),
        _ => throw BadArgument(fn, "environment", "R1", "must be Production or Test"),
    };

    /// <summary>The CNPJ or CPF element (receivedInvoice.R3). The check digits of an all-zero CNPJ are right, but no company has it.</summary>
    private static string TaxIdXml(string fn, string? taxId)
    {
        if (DocumentNumbers.CnpjOf(taxId) is { } cnpj && cnpj.Trim('0').Length > 0)
        {
            return $"<CNPJ>{cnpj}</CNPJ>";
        }

        return DocumentNumbers.CpfOf(taxId) is { } cpf ? $"<CPF>{cpf}</CPF>" : throw BadInput(fn, "taxId", "R3", "is not a valid CNPJ or CPF");
    }

    /// <summary>The cUFAutor element, or nothing without a state (receivedInvoice.R3).</summary>
    private static string StateXml(string fn, string? stateCode) =>
        stateCode is null ? "" : State.IsMatch(stateCode) ? $"<cUFAutor>{stateCode}</cUFAutor>" : throw BadArgument(fn, "stateCode", "R3", "must be the IBGE code of a state");

    /// <summary>An NSU with its 15 digits (receivedInvoice.R3).</summary>
    private static string NsuOf(string fn, string field, string? value) =>
        value is not null && Nsu.IsMatch(value) ? value.PadLeft(15, '0') : throw BadArgument(fn, field, "R3", "must be text of 1 to 15 digits");

    /// <summary>An NF-e key of model 55 (receivedInvoice.R3).</summary>
    private static string KeyOf(string fn, string? value) =>
        DocumentNumbers.NfeKeyOf(value) is { } key && key[20..22] == "55" ? key : throw BadInput(fn, Key, "R3", "is not a valid key of model 55");

    /// <summary>The answer in a SOAP reply and its documents, or its error (receivedInvoice.R5, R6).</summary>
    private static Answer Read(string fn, string field, string asked, string text)
    {
        XElement? root = Xml.RootOf(text, MaxTags);
        XElement? body = root?.Name == Soap + "Envelope" ? Xml.ElementAt(root, Soap, "Body") : null;
        XElement? result = Xml.ElementAt(body, Wsdl, "nfeDistDFeInteresseResponse", "nfeDistDFeInteresseResult");
        XElement? answer = Xml.ElementAt(result, ReceivedInvoiceDocument.Nfe, "retDistDFeInt");
        string status = ReceivedInvoiceDocument.TextAt(answer, "cStat") ?? "";
        if (answer is null || !Status.IsMatch(status))
        {
            throw BadShape(fn);
        }

        bool listed = field == AfterNsu;
        // A 656 counts whatever else is wrong: the caller must wait.
        if (status == "656")
        {
            // A caller who lost the position starts again from the one of a 656 (NT, 3.11.4.1).
            throw TooMany(fn, listed ? PositionAt(answer, "ultNSU") : "");
        }

        if (ComeOnce.Any(name => answer.Elements(ReceivedInvoiceDocument.Nfe + name).Skip(1).Any()))
        {
            throw BadShape(fn);
        }

        // A list has no "none", and it sends no key, so a 217 there is no answer to it.
        if (status == "137" || (status == "217" && !listed))
        {
            return new Answer(answer, [], asked);
        }

        if (status != "138")
        {
            throw Refusal(fn, field, status);
        }

        XElement[] zipped = [.. answer.Elements(ReceivedInvoiceDocument.Nfe + "loteDistDFeInt").Elements(ReceivedInvoiceDocument.Nfe + "docZip")];
        return zipped.Length > 0 && zipped.Length <= (listed ? PageSize : 1)
            ? new Answer(answer, [.. zipped.Select(ReceivedInvoiceDocument.DocumentOf)], asked)
            : throw BadShape(fn);
    }

    private static BrasilInterfaceApiException TooMany(string fn, string last)
    {
        string known = Nsu.IsMatch(last) ? $"; the last NSU is {last}" : "";
        return new BrasilInterfaceApiException(ApiErrorKind.RateLimited, fn, "receivedInvoice.R6", $"{fn}: cStat 656: too many queries, wait one hour{known}", TimeSpan.FromHours(1));
    }

    /// <summary>The error of a cStat, in our own words: the server's may quote the request (receivedInvoice.R6). A code about an argument that the function does not have is no answer to it.</summary>
    private static BrasilInterfaceApiException Refusal(string fn, string field, string status)
    {
        if (Auth.IsMatch(status))
        {
            return new BrasilInterfaceApiException(ApiErrorKind.Auth, fn, "receivedInvoice.R6", $"{fn}: cStat {status}: the certificate was refused");
        }

        if (status is "489" or "490")
        {
            return BadInput(fn, "taxId", "R6", $"was refused, cStat {status}");
        }

        if (status == "589" && field != Key)
        {
            return BadInput(fn, field, "R6", $"is over the last NSU, cStat {status}");
        }

        return field == Key && BadKey.IsMatch(status)
            ? BadInput(fn, field, "R6", $"gives no invoice, cStat {status}")
            : Upstream(fn, $"cStat {status}: the query was refused");
    }

    /// <summary>The text of an NSU, without the XML spaces around it (receivedInvoice.R6).</summary>
    private static string PositionAt(XElement answer, string name) => (ReceivedInvoiceDocument.TextAt(answer, name) ?? "").Trim(XmlSpaces);

    /// <summary>An NSU of the reply, or upstream.</summary>
    private static string ReplyNsu(string fn, XElement answer, string name) =>
        PositionAt(answer, name) is var nsu && Nsu.IsMatch(nsu) ? nsu : throw BadShape(fn);

    private static long NumberOf(string nsu) => long.Parse(nsu, NumberStyles.None, CultureInfo.InvariantCulture);

    /// <summary>Compares two NSU as numbers. The one of a document may have any length.</summary>
    private static bool SameNumber(string nsu, string asked) => Digits.IsMatch(nsu) && nsu.TrimStart('0') == asked.TrimStart('0');

    private static BrasilInterfaceApiException BadArgument(string fn, string field, string rule, string what) =>
        BrasilInterfaceApiException.BadArgument(fn, field, $"receivedInvoice.{rule}", $"{field} {what}");

    private static BrasilInterfaceApiException BadInput(string fn, string field, string rule, string what) =>
        BrasilInterfaceApiException.BadInput(fn, field, $"receivedInvoice.{rule}", $"{field} {what}");

    private static BrasilInterfaceApiException Upstream(string fn, string what) =>
        new(ApiErrorKind.Upstream, fn, "receivedInvoice.R6", $"{fn}: {what}");

    private static BrasilInterfaceApiException BadShape(string fn) => Upstream(fn, "the reply does not have the expected shape");
}
