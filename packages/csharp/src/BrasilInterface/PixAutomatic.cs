using System.Globalization;
using System.Linq;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace BrasilInterface;

/// <summary>What a recurrence id says.</summary>
/// <param name="AllowsRetry">Whether a charge can be tried again after its due date.</param>
/// <param name="Ispb">The ISPB of the institution that created it.</param>
/// <param name="CreatedOn">The day it was created, YYYY-MM-DD.</param>
public sealed record RecurrenceIdInfo(bool AllowsRetry, string Ispb, string CreatedOn);

/// <summary>The fields <see cref="PixAutomatic.BuildRecurrence(RecurrenceInput?)"/> takes, all text.</summary>
public sealed record RecurrenceInput
{
    /// <summary>The number of the contract, up to 35 characters (pixAutomatic.R4).</summary>
    public required string Contract { get; init; }

    /// <summary>The CPF or CNPJ of the payer, masked or not (pixAutomatic.R4).</summary>
    public required string PayerTaxId { get; init; }

    /// <summary>The name of the payer, up to 140 characters (pixAutomatic.R4).</summary>
    public required string PayerName { get; init; }

    /// <summary>The first day, YYYY-MM-DD (pixAutomatic.R6).</summary>
    public required string StartDate { get; init; }

    /// <summary>"SEMANAL", "MENSAL", "TRIMESTRAL", "SEMESTRAL" or "ANUAL" (pixAutomatic.R5).</summary>
    public required string Frequency { get; init; }

    /// <summary>"NAO_PERMITE" or "PERMITE_3R_7D" (pixAutomatic.R5).</summary>
    public required string RetryPolicy { get; init; }

    /// <summary>The last day (pixAutomatic.R6). Without it, there is no end.</summary>
    public string? EndDate { get; init; }

    /// <summary>What is charged, up to 35 characters (pixAutomatic.R4).</summary>
    public string? Description { get; init; }

    /// <summary>The fixed amount in reais (pixAutomatic.R7).</summary>
    public string? Amount { get; init; }

    /// <summary>When the amount varies, the lowest maximum the payer can set (pixAutomatic.R7).</summary>
    public string? MinimumAmount { get; init; }

    /// <summary>The number of the location, to show a QR code (pixAutomatic.R8).</summary>
    public string? Location { get; init; }

    /// <summary>The txid of the charge that is paid when the payer authorises (pixAutomatic.R8).</summary>
    public string? Txid { get; init; }
}

/// <summary>The fields <see cref="PixAutomatic.BuildConfirmation(ConfirmationInput?)"/> takes, all text.</summary>
public sealed record ConfirmationInput
{
    /// <summary>The recurrence id (pixAutomatic.R9).</summary>
    public required string RecurrenceId { get; init; }

    /// <summary>When the request expires, such as "2026-01-31T23:59:59-03:00" (pixAutomatic.R10).</summary>
    public required string ExpiresAt { get; init; }

    /// <summary>The CPF or CNPJ of the payer, masked or not (pixAutomatic.R11).</summary>
    public required string PayerTaxId { get; init; }

    /// <summary>The ISPB of the PSP of the payer (pixAutomatic.R11).</summary>
    public required string Ispb { get; init; }

    /// <summary>The account of the payer (pixAutomatic.R11).</summary>
    public required string Account { get; init; }

    /// <summary>The branch of the payer (pixAutomatic.R11).</summary>
    public string? Branch { get; init; }
}

/// <summary>The fields <see cref="PixAutomatic.BuildCharge(RecurringChargeInput?)"/> takes, all text.</summary>
public sealed record RecurringChargeInput
{
    /// <summary>The recurrence id (pixAutomatic.R9).</summary>
    public required string RecurrenceId { get; init; }

    /// <summary>The amount in reais (pixAutomatic.R7).</summary>
    public required string Amount { get; init; }

    /// <summary>The due date, YYYY-MM-DD (pixAutomatic.R6).</summary>
    public required string DueDate { get; init; }

    /// <summary>The account that receives (pixAutomatic.R11).</summary>
    public required string Account { get; init; }

    /// <summary>"CORRENTE", "POUPANCA" or "PAGAMENTO" (pixAutomatic.R12).</summary>
    public required string AccountType { get; init; }

    /// <summary>The branch that receives (pixAutomatic.R11).</summary>
    public string? Branch { get; init; }

    /// <summary>"true" or "false": move the due date to a business day (pixAutomatic.R13). Without it, "true".</summary>
    public string? AdjustToBusinessDay { get; init; }

    /// <summary>The text shown to the payer, up to 140 characters (pixAutomatic.R4).</summary>
    public string? Message { get; init; }
}

/// <summary>A recurrence that changed.</summary>
/// <param name="RecurrenceId">The recurrence id.</param>
/// <param name="Status">"CRIADA", "APROVADA", "REJEITADA", "EXPIRADA", "CANCELADA", or a status the API adds later.</param>
/// <param name="ReasonCode">The code of the rejection or cancellation, if any.</param>
/// <param name="Reason">The text of the rejection or cancellation, if any.</param>
public sealed record RecurrenceNotice(string RecurrenceId, string Status, string? ReasonCode, string? Reason);

/// <summary>A recurring charge that changed.</summary>
/// <param name="RecurrenceId">The recurrence id.</param>
/// <param name="Txid">The txid of the charge.</param>
/// <param name="Status">The status of the charge, as the PSP writes it.</param>
/// <param name="Amount">The amount in reais, if the notice has it.</param>
/// <param name="ReasonCode">The code of the rejection or cancellation, if any.</param>
/// <param name="Reason">The text of the rejection or cancellation, if any.</param>
public sealed record RecurringChargeNotice(string RecurrenceId, string Txid, string Status, string? Amount, string? ReasonCode, string? Reason);

/// <summary>Pix Automatico: the recurrence id, and the bodies of recurrences, confirmations and charges (pixAutomatic.R1 to R16).</summary>
public static class PixAutomatic
{
    private static readonly Regex IdForm = new(@"\AR([RN])([0-9A-Z]{8})([0-9]{4})([0-9]{2})([0-9]{2})[0-9A-Za-z]{11}\z", RegexOptions.CultureInvariant);
    private static readonly Regex TimeForm = new(@"\A([0-9]{4}-[0-9]{2}-[0-9]{2})T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]+)?(?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])\z", RegexOptions.CultureInvariant);
    private static readonly Regex IspbForm = new(@"\A[0-9A-Z]{8}\z", RegexOptions.CultureInvariant);
    private static readonly Regex LocationForm = new(@"\A[0-9]{1,16}\z", RegexOptions.CultureInvariant);
    private static readonly string[] Frequencies = ["SEMANAL", "MENSAL", "TRIMESTRAL", "SEMESTRAL", "ANUAL"];
    private static readonly string[] Policies = ["NAO_PERMITE", "PERMITE_3R_7D"];
    private static readonly string[] AccountTypes = ["CORRENTE", "POUPANCA", "PAGAMENTO"];
    private const long MaxSafeInteger = 9_007_199_254_740_991; // pixAutomatic.R8

    /// <summary>Whether the value is a well-formed recurrence id, idRec (pixAutomatic.R1), trimmed first. Never throws.</summary>
    public static bool IsValidRecurrenceId(string? value)
    {
        Match m = IdMatch(value);
        return m.Success && IsoDate.ParseDay(m.Groups[3].Value + "-" + m.Groups[4].Value + "-" + m.Groups[5].Value) is not null;
    }

    /// <summary>
    /// What a recurrence id says: whether it allows a retry, the ISPB and the creation date (pixAutomatic.R2).
    /// Throws <see cref="BrasilInterfaceException"/> (invalid_input) for an id that <see cref="IsValidRecurrenceId(string?)"/> refuses.
    /// </summary>
    public static RecurrenceIdInfo GetRecurrenceInfo(string? value)
    {
        if (!IsValidRecurrenceId(value))
        {
            const string fn = "pixAutomatic.getRecurrenceInfo";
            throw new BrasilInterfaceException(ErrorKind.InvalidInput, fn, "pixAutomatic.R1", $"{fn}: not a recurrence id");
        }

        Match m = IdMatch(value);
        return new RecurrenceIdInfo(
            m.Groups[1].Value == "R",
            m.Groups[2].Value,
            m.Groups[3].Value + "-" + m.Groups[4].Value + "-" + m.Groups[5].Value);
    }

    /// <summary>
    /// Builds the JSON body that creates a recurrence, for <c>POST /rec</c> of the Pix API (R3). It sends nothing.
    /// Throws <see cref="BrasilInterfaceException"/> (invalid_argument) for the first field that is wrong, or for a null record.
    /// </summary>
    public static string BuildRecurrence(RecurrenceInput? fields)
    {
        const string fn = "pixAutomatic.buildRecurrence";
        var r = new Reader(fn);
        if (fields is null)
        {
            throw r.Bad("fields", "R3");
        }

        string contract = r.Text("contract", "R4", 35, r.Required("contract", fields.Contract));
        string document = r.Document(r.Required("payerTaxId", fields.PayerTaxId), "R4");
        string name = r.Text("payerName", "R4", 140, r.Required("payerName", fields.PayerName));
        string start = r.Day("startDate", r.Required("startDate", fields.StartDate));
        string frequency = r.Choice("frequency", "R5", Frequencies, r.Required("frequency", fields.Frequency));
        string policy = r.Choice("retryPolicy", "R5", Policies, r.Required("retryPolicy", fields.RetryPolicy));
        string end = "";
        if (fields.EndDate is { } last)
        {
            if (string.CompareOrdinal(r.Day("endDate", last), start) < 0)
            {
                throw r.Bad("endDate", "R6");
            }

            end = "\"dataFinal\":\"" + last + "\",";
        }

        string about = fields.Description is null ? "" : ",\"objeto\":" + r.Text("description", "R4", 35, fields.Description);
        string value = r.Value(fields.Amount, fields.MinimumAmount);
        string loc = "";
        if (fields.Location is { } location)
        {
            if (!LocationForm.IsMatch(location))
            {
                throw r.Bad("location", "R8");
            }

            long number = long.Parse(location, CultureInfo.InvariantCulture);
            if (number > MaxSafeInteger)
            {
                throw r.Bad("location", "R8");
            }

            loc = ",\"loc\":" + number.ToString(CultureInfo.InvariantCulture);
        }

        string journey = "";
        if (fields.Txid is { } txid)
        {
            if (!PixCharge.IsValidTxid(txid) || Normalise.Trim(txid) != txid)
            {
                throw r.Bad("txid", "R8");
            }

            journey = ",\"ativacao\":{\"dadosJornada\":{\"txid\":\"" + txid + "\"}}";
        }

        string link = "\"vinculo\":{\"contrato\":" + contract + ",\"devedor\":{" + document + ",\"nome\":" + name + "}" + about + "}";
        string calendar = "\"calendario\":{\"dataInicial\":\"" + start + "\"," + end + "\"periodicidade\":\"" + frequency + "\"}";
        return "{" + link + "," + calendar + value + ",\"politicaRetentativa\":\"" + policy + "\"" + loc + journey + "}";
    }

    /// <summary>
    /// Builds the JSON body that asks the payer to confirm a recurrence, for <c>POST /solicrec</c> of the Pix API (R3). It sends
    /// nothing. The errors are those of <see cref="BuildRecurrence(RecurrenceInput?)"/>.
    /// </summary>
    public static string BuildConfirmation(ConfirmationInput? fields)
    {
        const string fn = "pixAutomatic.buildConfirmation";
        var r = new Reader(fn);
        if (fields is null)
        {
            throw r.Bad("fields", "R3");
        }

        string id = r.Id(fields.RecurrenceId);
        string expiresAt = r.Required("expiresAt", fields.ExpiresAt);
        Match time = TimeForm.Match(expiresAt);
        if (!time.Success || IsoDate.ParseDay(time.Groups[1].Value) is null)
        {
            throw r.Bad("expiresAt", "R10");
        }

        string document = r.Document(r.Required("payerTaxId", fields.PayerTaxId), "R11");
        string ispb = r.Required("ispb", fields.Ispb);
        if (!IspbForm.IsMatch(ispb))
        {
            throw r.Bad("ispb", "R11");
        }

        string account = r.Account(fields.Account);
        string payer = r.Member("agencia", "branch", "R11", 4, fields.Branch) + account + "," + document;
        string calendar = "\"calendario\":{\"dataExpiracaoSolicitacao\":\"" + expiresAt + "\"}";
        return "{" + id + "," + calendar + ",\"destinatario\":{" + payer + ",\"ispbParticipante\":\"" + ispb + "\"}}";
    }

    /// <summary>
    /// Builds the JSON body of a charge of a recurrence, for <c>PUT /cobr/{txid}</c> or <c>POST /cobr</c> of the Pix API (R3).
    /// It sends nothing. The errors are those of <see cref="BuildRecurrence(RecurrenceInput?)"/>.
    /// </summary>
    public static string BuildCharge(RecurringChargeInput? fields)
    {
        const string fn = "pixAutomatic.buildCharge";
        var r = new Reader(fn);
        if (fields is null)
        {
            throw r.Bad("fields", "R3");
        }

        string id = r.Id(fields.RecurrenceId);
        string amount = PixFields.Money(r.Positive("amount", "R7", r.Required("amount", fields.Amount)));
        string dueDate = r.Day("dueDate", r.Required("dueDate", fields.DueDate));
        string account = r.Account(fields.Account);
        string type = r.Choice("accountType", "R12", AccountTypes, r.Required("accountType", fields.AccountType));
        string branch = r.Member("agencia", "branch", "R11", 4, fields.Branch);
        string adjust = r.Choice("adjustToBusinessDay", "R13", ["true", "false"], fields.AdjustToBusinessDay ?? "true");
        string start = "{" + id + "," + r.Member("infoAdicional", "message", "R4", 140, fields.Message);
        string middle = "\"calendario\":{\"dataDeVencimento\":\"" + dueDate + "\"},\"valor\":{\"original\":" + amount + "}";
        string receiver = "\"recebedor\":{" + branch + account + ",\"tipoConta\":\"" + type + "\"}";
        return start + middle + ",\"ajusteDiaUtil\":" + adjust + "," + receiver + "}";
    }

    /// <summary>
    /// The recurrences of a notification, in order (pixAutomatic.R15). Throws <see cref="BrasilInterfaceException"/> (invalid_input)
    /// for a body that is not the JSON of a recurrence notification.
    /// </summary>
    public static IReadOnlyList<RecurrenceNotice> GetRecurrences(string? body)
    {
        const string fn = "pixAutomatic.getRecurrences";
        var read = new PixBody(fn, "R14");
        using JsonDocument doc = read.Parse(body);
        List<JsonElement> items = read.Items(doc.RootElement, "recs", "R15") ?? throw read.Bad("recs", "R15");
        return items.Select(item => Notice(read, item)).ToList();
    }

    /// <summary>The recurring charges of a notification, in order (pixAutomatic.R16). The errors are those of <see cref="GetRecurrences(string?)"/>.</summary>
    public static IReadOnlyList<RecurringChargeNotice> GetCharges(string? body)
    {
        const string fn = "pixAutomatic.getCharges";
        var read = new PixBody(fn, "R14");
        using JsonDocument doc = read.Parse(body);
        List<JsonElement> items = read.Items(doc.RootElement, "cobsr", "R16") ?? throw read.Bad("cobsr", "R16");
        return items.Select(item =>
        {
            RecurrenceNotice notice = Notice(read, item);
            return new RecurringChargeNotice(
                notice.RecurrenceId,
                read.Required(item, "txid"),
                notice.Status,
                read.OptionalAmount(read.Child(item, "valor"), "original"),
                notice.ReasonCode,
                notice.Reason);
        }).ToList();
    }

    private static Match IdMatch(string? value) => IdForm.Match(Normalise.Bounded(value) ?? "");

    /// <summary>The fields both notices have. The reason is <c>encerramento.rejeicao</c> when it is there and not empty, else <c>encerramento.cancelamento</c> (pixAutomatic.R14).</summary>
    private static RecurrenceNotice Notice(PixBody read, JsonElement node)
    {
        JsonElement? end = read.Child(node, "encerramento");
        JsonElement? rejection = read.Child(end, "rejeicao");
        JsonElement? why = rejection is { } filled && filled.EnumerateObject().Any() ? rejection : read.Child(end, "cancelamento");
        return new RecurrenceNotice(
            read.Required(node, "idRec"),
            read.Required(node, "status"),
            read.Optional(why, "codigo"),
            read.Optional(why, "descricao"));
    }

    /// <summary>Reads the fields of one request in the order of its type, and gives the error of the first one that is wrong.</summary>
    private sealed class Reader(string fn) : PixFields.FieldReader(fn, "R3")
    {
        /// <summary>A day that exists, as it came (pixAutomatic.R6).</summary>
        public string Day(string field, string text) => IsoDate.ParseDay(text) is null ? throw Bad(field, "R6") : text;

        /// <summary>The recurrence id, trimmed and quoted as <c>idRec</c> (R9).</summary>
        public string Id(string? value)
        {
            string id = Normalise.Trim(Required("recurrenceId", value));
            return PixAutomatic.IsValidRecurrenceId(id) ? "\"idRec\":\"" + id + "\"" : throw Bad("recurrenceId", "R9");
        }

        /// <summary>The account of a bank account, quoted as <c>conta</c> (R11).</summary>
        public string Account(string? value) => "\"conta\":" + Text("account", "R11", 20, Required("account", value));

        /// <summary>The <c>valor</c> member of a recurrence, with its comma, or nothing when there is no amount (R7).</summary>
        public string Value(string? fixedAmount, string? lowest)
        {
            long? amount = fixedAmount is null ? null : Positive("amount", "R7", fixedAmount);
            if (lowest is null)
            {
                return amount is { } fixedCents ? ",\"valor\":{\"valorRec\":" + PixFields.Money(fixedCents) + "}" : "";
            }

            long minimum = Positive("minimumAmount", "R7", lowest);
            if (amount is not null)
            {
                throw Bad("minimumAmount", "R7");
            }

            return ",\"valor\":{\"valorMinimoRecebedor\":" + PixFields.Money(minimum) + "}";
        }
    }
}
