namespace BrasilInterface.Apis;

/// <summary>The service that ReceivedInvoice asks (receivedInvoice.R1).</summary>
public enum ReceivedInvoiceEnvironment
{
    /// <summary>The real one.</summary>
    Production,
    /// <summary>The one for tests, homologação.</summary>
    Test,
}

/// <summary>What every function of ReceivedInvoice needs. ToString hides the certificate, the key and the tax id.</summary>
public abstract record ReceivedInvoiceRequest
{
    private protected ReceivedInvoiceRequest()
    {
    }

    /// <summary>The certificate of the company or person in PEM, then any others of its chain (receivedInvoice.R2).</summary>
    public required string CertificatePem { get; init; }

    /// <summary>The key of the certificate, RSA or EC, in PEM and not encrypted. Keep it as you keep a password.</summary>
    public required string PrivateKeyPem { get; init; }

    /// <summary>The CNPJ, letters included, or the CPF to read for, with or without its mask (receivedInvoice.R3).</summary>
    public required string TaxId { get; init; }

    /// <summary>Null means Production.</summary>
    public ReceivedInvoiceEnvironment? Environment { get; init; }

    /// <summary>The IBGE code of a state, for example 35. Null means none.</summary>
    public string? StateCode { get; init; }

    /// <summary>The request with only its environment and state (receivedInvoice.R10).</summary>
    public sealed override string ToString() => $"{GetType().Name} {{ Environment = {Environment}, StateCode = {StateCode} }}";
}

/// <summary>What ReceivedInvoice.ListSinceAsync needs.</summary>
public sealed record ListSinceRequest : ReceivedInvoiceRequest
{
    /// <summary>The LastNsu of the page before: 1 to 15 digits. Null means 0, the first one the service has.</summary>
    public string? AfterNsu { get; init; }
}

/// <summary>What ReceivedInvoice.GetByNsuAsync needs.</summary>
public sealed record GetByNsuRequest : ReceivedInvoiceRequest
{
    /// <summary>1 to 15 digits.</summary>
    public required string Nsu { get; init; }
}

/// <summary>What ReceivedInvoice.GetByKeyAsync needs.</summary>
public sealed record GetByKeyRequest : ReceivedInvoiceRequest
{
    /// <summary>The 44 characters of an NF-e key of model 55, with or without spaces.</summary>
    public required string Key { get; init; }
}

/// <summary>The options of ReceivedInvoice. BaseUrl is only for a fake server, https://127.0.0.1:port/, and needs ServerCaPem (receivedInvoice.R1).</summary>
public sealed record ReceivedInvoiceOptions : ClientOptions
{
    /// <summary>The only root trusted for the fake server, in PEM.</summary>
    public string? ServerCaPem { get; init; }
}

/// <summary>What a document is, by its root element (receivedInvoice.R8).</summary>
public enum ReceivedDocumentType
{
    /// <summary>A whole invoice, nfeProc.</summary>
    Invoice,
    /// <summary>resNFe.</summary>
    InvoiceSummary,
    /// <summary>A whole event, procEventoNFe.</summary>
    Event,
    /// <summary>resEvento.</summary>
    EventSummary,
    /// <summary>Any other.</summary>
    Other,
    /// <summary>One that could not be read. Its NSU still counts.</summary>
    Unreadable,
}

/// <summary>What the tax authority made of an invoice.</summary>
public enum InvoiceStatus
{
    /// <summary>It is valid.</summary>
    Authorized,
    /// <summary>It was refused for good.</summary>
    Denied,
    /// <summary>It was valid, and the issuer took it back.</summary>
    Cancelled,
}

/// <summary>The main fields of an invoice, as sent.</summary>
/// <param name="IssuerTaxId">The CNPJ or CPF of the issuer.</param>
/// <param name="IssuerName">The name of the issuer.</param>
/// <param name="IssuedAt">When it was issued.</param>
/// <param name="Total">The total value.</param>
/// <param name="Status">Null when the document does not say one of the three.</param>
public sealed record InvoiceSummary(string IssuerTaxId, string IssuerName, string IssuedAt, string Total, InvoiceStatus? Status);

/// <summary>The main fields of an event, as sent.</summary>
/// <param name="Code">The code of the event.</param>
/// <param name="Sequence">Its number among the events of this code.</param>
/// <param name="Description">Its name.</param>
/// <param name="OccurredAt">When it happened.</param>
/// <param name="Protocol">The protocol of the event.</param>
public sealed record EventSummary(string Code, string Sequence, string Description, string OccurredAt, string Protocol);

/// <summary>One document. Its XML signature is not checked (receivedInvoice.R9).</summary>
/// <param name="Nsu">Its number, or null when absent.</param>
/// <param name="Schema">The schema the service names, for example resNFe_v1.01.xsd.</param>
/// <param name="Type">What it is.</param>
/// <param name="Xml">The text as sent, to store. Null for bad base64, gzip or UTF-8, or over 1 MiB.</param>
/// <param name="Key">The NF-e key, or null when the document has none of the right shape.</param>
/// <param name="Invoice">Null when a field of it, Status apart, is absent, empty or comes twice.</param>
/// <param name="Event">Null when a field of it is absent, empty or comes twice.</param>
public sealed record ReceivedDocument(string? Nsu, string? Schema, ReceivedDocumentType Type, string? Xml, string? Key, InvoiceSummary? Invoice, EventSummary? Event);

/// <summary>The answer of ReceivedInvoice.ListSinceAsync (receivedInvoice.R7).</summary>
/// <param name="Documents">At most 50, in the order sent.</param>
/// <param name="LastNsu">Keep it, and send it as the next AfterNsu.</param>
/// <param name="MaxNsu">The last NSU the service has for the company.</param>
/// <param name="HasMore">When false, wait one hour before the next call: an earlier one blocks the CNPJ.</param>
public sealed record ReceivedInvoicePage(IReadOnlyList<ReceivedDocument> Documents, string LastNsu, string MaxNsu, bool HasMore);
