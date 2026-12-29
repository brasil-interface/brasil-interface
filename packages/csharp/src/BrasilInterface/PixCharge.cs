using System.Globalization;
using System.Linq;
using System.Text.RegularExpressions;

namespace BrasilInterface;

/// <summary>The fields <see cref="PixCharge.BuildImmediate(ImmediateChargeInput?)"/> takes, all text.</summary>
public sealed record ImmediateChargeInput
{
    /// <summary>The Pix key that receives (R4).</summary>
    public required string Receiver { get; init; }

    /// <summary>The amount in reais, such as "37.00" (R5).</summary>
    public required string Amount { get; init; }

    /// <summary>The CPF or CNPJ of the payer, masked or not (R6). Comes with <see cref="PayerName"/>.</summary>
    public string? PayerTaxId { get; init; }

    /// <summary>The name of the payer, up to 200 characters (R7).</summary>
    public string? PayerName { get; init; }

    /// <summary>The time to live in seconds (R8). Without it, one day.</summary>
    public string? Expiration { get; init; }

    /// <summary>The text shown to the payer, up to 140 characters (R9).</summary>
    public string? Message { get; init; }
}

/// <summary>The fields <see cref="PixCharge.BuildDue(DueChargeInput?)"/> takes, all text.</summary>
public sealed record DueChargeInput
{
    /// <summary>The Pix key that receives (R4).</summary>
    public required string Receiver { get; init; }

    /// <summary>The amount in reais, such as "123.45" (R5).</summary>
    public required string Amount { get; init; }

    /// <summary>The due date, YYYY-MM-DD (R10).</summary>
    public required string DueDate { get; init; }

    /// <summary>The CPF or CNPJ of the payer, masked or not (R6).</summary>
    public required string PayerTaxId { get; init; }

    /// <summary>The name of the payer, up to 200 characters (R7).</summary>
    public required string PayerName { get; init; }

    /// <summary>For how many days after the due date it can be paid (R11). Without it, 30.</summary>
    public string? ValidityDays { get; init; }

    /// <summary>"1" fixed amount, "2" percent (R12).</summary>
    public string? FineType { get; init; }

    /// <summary>The fine, in reais or percent, with the form of R5 (R12).</summary>
    public string? FineValue { get; init; }

    /// <summary>"1" to "8": amount or percent, per day, month or year, in calendar or business days (R13).</summary>
    public string? InterestType { get; init; }

    /// <summary>The interest, in reais or percent, with the form of R5 (R13).</summary>
    public string? InterestValue { get; init; }

    /// <summary>"1" fixed amount, "2" percent (R14).</summary>
    public string? RebateType { get; init; }

    /// <summary>The rebate, in reais or percent, with the form of R5 (R14).</summary>
    public string? RebateValue { get; init; }

    /// <summary>"1" and "2" until <see cref="DiscountDate"/>; "3" to "6" for each day of early payment (R15).</summary>
    public string? DiscountType { get; init; }

    /// <summary>The discount, in reais or percent, with the form of R5 (R15).</summary>
    public string? DiscountValue { get; init; }

    /// <summary>The last day of a discount of type "1" or "2" (R15).</summary>
    public string? DiscountDate { get; init; }

    /// <summary>The text shown to the payer, up to 140 characters (R9).</summary>
    public string? Message { get; init; }
}

/// <summary>Pix charges: the JSON body that creates a charge in the Pix API, the txid rule and the last day a charge can be paid (pixCharge.R1 to R19).</summary>
public static class PixCharge
{
    /// <summary>Options of <see cref="GetLastPaymentDate(string?, long, IReadOnlyList{string}?, GetLastPaymentDateOptions?)"/>.</summary>
    public sealed record GetLastPaymentDateOptions
    {
        /// <summary>The UF of the payer, e.g. "SP". Adds that UF's holidays to the national ones. Null for national holidays only.</summary>
        public string? Uf { get; init; }
    }

    private const long HundredPercent = 10_000; // in hundredths
    private const long MaxSeconds = 2_147_483_647; // R8
    private const long DefaultSeconds = 86_400; // R8: one day
    private const long DefaultValidityDays = 30; // R11
    private static readonly long LastDay = IsoDate.DayOf(9999, 12, 31);
    private static readonly Regex TxidForm = Rx(@"\A[0-9A-Za-z]{26,35}\z");
    private static readonly Regex MoneyForm = Rx(@"\A(0|[1-9][0-9]{0,9})(?:\.([0-9]{1,2}))?\z");
    private static readonly Regex SecondsForm = Rx(@"\A[0-9]{1,10}\z");
    private static readonly Regex DaysForm = Rx(@"\A[0-9]{1,4}\z");
    private static readonly Regex JsonEscape = Rx(@"[""\\]");

    /// <summary>Whether the value can be the txid of a charge: 26 to 35 letters and digits, with the ends trimmed (R1). Never throws.</summary>
    public static bool IsValidTxid(string? value) => Normalise.Bounded(value) is { } txid && TxidForm.IsMatch(txid);

    /// <summary>
    /// Builds the JSON body of an immediate charge, for <c>PUT /cob/{txid}</c> or <c>POST /cob</c> of the Pix API (R3). It sends
    /// nothing. Throws <see cref="BrasilInterfaceException"/> (invalid_argument) for the first field that is wrong, or for a null record.
    /// </summary>
    public static string BuildImmediate(ImmediateChargeInput? fields)
    {
        const string fn = "pixCharge.buildImmediate";
        if (fields is null)
        {
            throw NoFields(fn);
        }

        var r = new Reader(fn);
        string key = r.Key(fields.Receiver);
        long amount = r.Positive("amount", "R5", r.Required("amount", fields.Amount));
        string payer = r.OptionalPayer(fields.PayerTaxId, fields.PayerName);
        long seconds = r.Whole("expiration", "R8", SecondsForm, DefaultSeconds, fields.Expiration);
        if (seconds < 1 || seconds > MaxSeconds)
        {
            throw r.Bad("expiration", "R8");
        }

        return "{\"calendario\":{\"expiracao\":" + Int(seconds) + "}" + payer
            + ",\"valor\":{\"original\":" + Money(amount) + "}" + End(r, key, fields.Message);
    }

    /// <summary>
    /// Builds the JSON body of a charge with a due date, for <c>PUT /cobv/{txid}</c> of the Pix API (R3). It sends nothing and
    /// has no clock: the PSP refuses a due date in the past. The errors are those of <see cref="BuildImmediate(ImmediateChargeInput?)"/>.
    /// </summary>
    public static string BuildDue(DueChargeInput? fields)
    {
        const string fn = "pixCharge.buildDue";
        if (fields is null)
        {
            throw NoFields(fn);
        }

        var r = new Reader(fn);
        string key = r.Key(fields.Receiver);
        long amount = r.Positive("amount", "R5", r.Required("amount", fields.Amount));
        string dueDate = r.Required("dueDate", fields.DueDate);
        long due = IsoDate.ParseDay(dueDate) ?? throw r.Bad("dueDate", "R10");
        string payer = r.Payer(r.Document(r.Required("payerTaxId", fields.PayerTaxId)), r.Required("payerName", fields.PayerName));
        long days = r.Whole("validityDays", "R11", DaysForm, DefaultValidityDays, fields.ValidityDays);
        var fine = r.Pair("fine", "R12", "12", fields.FineType, fields.FineValue);
        var interest = r.Pair("interest", "R13", "12345678", fields.InterestType, fields.InterestValue);
        var rebate = r.Pair("rebate", "R14", "12", fields.RebateType, fields.RebateValue);
        if (rebate is { } rb && rb.Value >= (rb.Type == "1" ? amount : HundredPercent))
        {
            throw r.Bad("rebateValue", "R14");
        }

        var discount = r.Pair("discount", "R15", "123456", fields.DiscountType, fields.DiscountValue);
        if (discount is { } dc && dc.Value >= ("134".Contains(dc.Type, StringComparison.Ordinal) ? amount : HundredPercent))
        {
            throw r.Bad("discountValue", "R15");
        }

        string? until = fields.DiscountDate;
        bool fixedDate = discount is { Type: "1" or "2" };
        long? last = IsoDate.ParseDay(until);
        if (fixedDate ? last is null || last > due : until is not null)
        {
            throw r.Bad("discountDate", "R15");
        }

        string values = "\"original\":" + Money(amount);
        if (fine is { } f)
        {
            values += ",\"multa\":" + Mode(f);
        }

        if (interest is { } j)
        {
            values += ",\"juros\":" + Mode(j);
        }

        if (rebate is { } ab)
        {
            values += ",\"abatimento\":" + Mode(ab);
        }

        if (discount is { } desc)
        {
            string perc = "\"valorPerc\":" + Money(desc.Value);
            string how = fixedDate ? "\"descontoDataFixa\":[{\"data\":\"" + until + "\"," + perc + "}]" : perc;
            values += ",\"desconto\":{\"modalidade\":" + desc.Type + "," + how + "}";
        }

        return "{\"calendario\":{\"dataDeVencimento\":\"" + dueDate + "\",\"validadeAposVencimento\":" + Int(days) + "}" + payer
            + ",\"valor\":{" + values + "}" + End(r, key, fields.Message);
    }

    /// <summary>
    /// The last day a charge with a due date can be paid (R16). A due date that is not a business day moves to the next
    /// one, <paramref name="validityDays"/> calendar days are counted from it, and the last day moves the same way.
    /// <paramref name="closedDays"/> lists the holidays of the payer's city, which the library does not know. Pass an empty list for none.
    /// Throws <see cref="BrasilInterfaceException"/>: invalid_input for a bad due date, invalid_argument for bad
    /// <paramref name="validityDays"/>, <paramref name="closedDays"/> or options, unsupported for a UF whose holidays are on hold,
    /// out_of_range past 9999-12-31.
    /// </summary>
    public static string GetLastPaymentDate(string? dueDate, long validityDays, IReadOnlyList<string>? closedDays) =>
        GetLastPaymentDate(dueDate, validityDays, closedDays, new GetLastPaymentDateOptions());

    /// <summary>The last day of a charge under the options. See <see cref="GetLastPaymentDate(string?, long, IReadOnlyList{string}?)"/>.</summary>
    public static string GetLastPaymentDate(string? dueDate, long validityDays, IReadOnlyList<string>? closedDays, GetLastPaymentDateOptions? options)
    {
        const string fn = "pixCharge.getLastPaymentDate";
        options ??= new GetLastPaymentDateOptions();
        var calendar = new BrDate.BusinessDays(BrDate.RowsFor(fn, options.Uf, "pixCharge.R17"));
        if (validityDays < 0)
        {
            throw BrasilInterfaceException.BadArgument(fn, "validityDays", "pixCharge.R18", "validityDays must be 0 or more");
        }

        if (closedDays is null)
        {
            throw ClosedDaysError(fn);
        }

        var closed = new HashSet<long>();
        foreach (string item in closedDays)
        {
            closed.Add(IsoDate.ParseDay(item) ?? throw ClosedDaysError(fn));
        }

        long due = IsoDate.ParseDay(dueDate)
            ?? throw new BrasilInterfaceException(ErrorKind.InvalidInput, fn, "pixCharge.R18", $"{fn}: the due date is not a real day");
        long Open(long from)
        {
            long day = from;
            while (IsoDate.InRange(day) && (!calendar.IsBusiness(day) || closed.Contains(day)))
            {
                day++;
            }

            return day;
        }

        BrasilInterfaceException PastEnd() =>
            new(ErrorKind.OutOfRange, fn, "pixCharge.R19", $"{fn}: the last day is after 9999-12-31");
        long first = Open(due);
        // Checked against the days left before the sum, so a huge validityDays cannot overflow.
        if (validityDays > LastDay - first)
        {
            throw PastEnd();
        }

        long last = Open(first + validityDays);
        return IsoDate.InRange(last) ? IsoDate.Of(last) : throw PastEnd();
    }

    /// <summary>The error for a fields argument that is not a record (R3).</summary>
    private static BrasilInterfaceException NoFields(string fn) =>
        BrasilInterfaceException.BadArgument(fn, "fields", "pixCharge.R3", "fields must be an object");

    /// <summary>The error for a closedDays argument that is not a list of dates (R17).</summary>
    private static BrasilInterfaceException ClosedDaysError(string fn) =>
        BrasilInterfaceException.BadArgument(fn, "closedDays", "pixCharge.R17", "closedDays must be a list of dates");

    /// <summary>Text as a JSON string. The fields have no control character, so only the quote and the backslash need one (R3).</summary>
    private static string Quote(string text) => "\"" + JsonEscape.Replace(text, @"\$0") + "\"";

    /// <summary>The amount in hundredths, or null when the text is not the form of R5 or is zero.</summary>
    private static long? Cents(string text)
    {
        Match m = MoneyForm.Match(text);
        if (!m.Success)
        {
            return null;
        }

        long cents = long.Parse(m.Groups[1].Value + m.Groups[2].Value.PadRight(2, '0'), CultureInfo.InvariantCulture);
        return cents > 0 ? cents : null;
    }

    /// <summary>Hundredths with two places, in quotes (R5).</summary>
    private static string Money(long cents)
    {
        string digits = Int(cents).PadLeft(3, '0');
        return "\"" + digits[..^2] + "." + digits[^2..] + "\"";
    }

    private static string Int(long n) => n.ToString(CultureInfo.InvariantCulture);

    private static Regex Rx(string pattern) => new(pattern, RegexOptions.CultureInvariant);

    /// <summary>The fine, interest, rebate or discount object: the type and the value, in percent or reais (R12 to R15).</summary>
    private static string Mode((string Type, long Value) pair) =>
        "{\"modalidade\":" + pair.Type + ",\"valorPerc\":" + Money(pair.Value) + "}";

    /// <summary>The closing members: <c>chave</c>, and <c>solicitacaoPagador</c> when there is a message (R4, R9).</summary>
    private static string End(Reader r, string key, string? message) =>
        ",\"chave\":" + key + (message is null ? "" : ",\"solicitacaoPagador\":" + r.Text("message", "R9", 140, message)) + "}";

    /// <summary>Reads the fields of one charge in the order of the type, and gives the error of the first one that is wrong.</summary>
    private sealed class Reader(string fn)
    {
        /// <summary>The error for a field, named by the field and the rule it breaks (C-ERR-3).</summary>
        public BrasilInterfaceException Bad(string field, string rule) =>
            BrasilInterfaceException.BadArgument(fn, field, "pixCharge." + rule, $"bad {field}");

        /// <summary>The text of a field that must be there (R3).</summary>
        public string Required(string field, string? value) => value ?? throw Bad(field, "R3");

        /// <summary>The Pix key that receives, trimmed and quoted (R4).</summary>
        public string Key(string? value)
        {
            string key = Required("receiver", value);
            return PixKey.IsValid(key) ? Quote(Normalise.Trim(key)) : throw Bad("receiver", "R4");
        }

        /// <summary>An amount above zero, in hundredths (R5, or the rule given).</summary>
        public long Positive(string field, string rule, string text) => Cents(text) ?? throw Bad(field, rule);

        /// <summary>A whole number in the shape given, or the standard value when the field is absent.</summary>
        public long Whole(string field, string rule, Regex shape, long standard, string? text) =>
            text is null ? standard : shape.IsMatch(text) ? long.Parse(text, CultureInfo.InvariantCulture) : throw Bad(field, rule);

        /// <summary>A text of 1 to <paramref name="max"/> characters with no control character, quoted (R2, or the rule given).</summary>
        public string Text(string field, string rule, int max, string text)
        {
            int length = Normalise.CodePoints(text);
            if (length < 1 || length > max)
            {
                throw Bad(field, rule);
            }

            return text.Any(char.IsControl) ? throw Bad(field, "R2") : Quote(text);
        }

        /// <summary>The <c>cpf</c> or <c>cnpj</c> member of the payer, without the mask (R6).</summary>
        public string Document(string id) =>
            Cpf.IsValid(id) ? "\"cpf\":\"" + Cpf.Parse(id) + "\""
            : Cnpj.IsValid(id) ? "\"cnpj\":\"" + Cnpj.Parse(id) + "\""
            : throw Bad("payerTaxId", "R6");

        /// <summary>The <c>devedor</c> member, with a comma before it. The name is read after the document (R7).</summary>
        public string Payer(string document, string name) =>
            ",\"devedor\":{" + document + ",\"nome\":" + Text("payerName", "R7", 200, name) + "}";

        /// <summary>The <c>devedor</c> member of an immediate charge, or "" when both the document and the name are left out (R6, R7).</summary>
        public string OptionalPayer(string? id, string? name)
        {
            string? document = id is null ? null : Document(id);
            if (document is null && name is null)
            {
                return "";
            }

            if (document is null || name is null)
            {
                throw Bad("payerName", "R7");
            }

            return Payer(document, name);
        }

        /// <summary>The type and the value of a fine, interest, rebate or discount, or null when both are left out. The type is one character of <paramref name="types"/>.</summary>
        public (string Type, long Value)? Pair(string name, string rule, string types, string? type, string? value)
        {
            if (type is not null && !(type.Length == 1 && types.Contains(type[0], StringComparison.Ordinal)))
            {
                throw Bad(name + "Type", rule);
            }

            if (type is null && value is null)
            {
                return null;
            }

            if (type is null || value is null)
            {
                throw Bad(name + "Value", rule);
            }

            return (type, Positive(name + "Value", rule, value));
        }
    }
}
