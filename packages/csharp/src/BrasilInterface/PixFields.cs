using System.Globalization;
using System.Linq;
using System.Text.RegularExpressions;

namespace BrasilInterface;

/// <summary>
/// The rules the Pix bodies share: the JSON quoting, the amounts and the reader of the text fields (pixFields.ts).
/// Internal: the public functions are in <see cref="PixCharge"/>, <see cref="PixPayment"/> and <see cref="PixAutomatic"/>.
/// </summary>
internal static class PixFields
{
    private static readonly Regex MoneyForm = new(@"\A(0|[1-9][0-9]{0,9})(?:\.([0-9]{1,2}))?\z", RegexOptions.CultureInvariant);
    // UTF-8 cannot carry half of a surrogate pair, so it is not text (DEC-414).
    private static readonly Regex LoneSurrogate =
        new(@"[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]", RegexOptions.CultureInvariant);
    private static readonly Regex JsonEscape = new(@"[""\\]", RegexOptions.CultureInvariant);

    /// <summary>Text as a JSON string. The fields have no control character, so only the quote and the backslash need one (pixCharge.R3).</summary>
    internal static string Quote(string text) => "\"" + JsonEscape.Replace(text, @"\$0") + "\"";

    /// <summary>Hundredths with two places, in quotes (pixCharge.R5).</summary>
    internal static string Money(long cents)
    {
        string digits = cents.ToString(CultureInfo.InvariantCulture).PadLeft(3, '0');
        return "\"" + digits[..^2] + "." + digits[^2..] + "\"";
    }

    /// <summary>The amount in hundredths, or null when the text is not the form of pixCharge.R5 or is zero.</summary>
    internal static long? Cents(string text)
    {
        Match m = MoneyForm.Match(text);
        if (!m.Success)
        {
            return null;
        }

        long cents = long.Parse(m.Groups[1].Value + m.Groups[2].Value.PadRight(2, '0'), CultureInfo.InvariantCulture);
        return cents > 0 ? cents : null;
    }

    /// <summary>
    /// Reads the text fields of one Pix request in the order its type gives, and gives the error of the first one that is
    /// wrong. <paramref name="shape"/> is the rule of a required field that is missing. <paramref name="control"/> is the rule
    /// a control character breaks, when that is not the rule of the field.
    /// </summary>
    internal class FieldReader(string fn, string shape, string? control = null)
    {
        /// <summary>The error for a field, named by the field and the rule it breaks (C-ERR-3).</summary>
        public BrasilInterfaceException Bad(string field, string rule) =>
            BrasilInterfaceException.BadArgument(fn, field, fn.Split('.')[0] + "." + rule, $"bad {field}");

        /// <summary>The text of a field that must be there.</summary>
        public string Required(string field, string? value) => value ?? throw Bad(field, shape);

        /// <summary>An amount above zero, in hundredths.</summary>
        public long Positive(string field, string rule, string text) => Cents(text) ?? throw Bad(field, rule);

        /// <summary>A text of 1 to <paramref name="max"/> code points with no control character, quoted.</summary>
        public string Text(string field, string rule, int max, string text)
        {
            if (LoneSurrogate.IsMatch(text))
            {
                throw Bad(field, shape);
            }

            int length = Normalise.CodePoints(text);
            if (length < 1 || length > max)
            {
                throw Bad(field, rule);
            }

            return text.Any(char.IsControl) ? throw Bad(field, control ?? rule) : Quote(text);
        }

        /// <summary>The member <c>"json":"text",</c> with its comma, or nothing when the field is absent.</summary>
        public string Member(string json, string field, string rule, int max, string? text) =>
            text is null ? "" : "\"" + json + "\":" + Text(field, rule, max, text) + ",";

        /// <summary>The <c>cpf</c> or <c>cnpj</c> member of the payer, without the mask.</summary>
        public string Document(string id, string rule) =>
            Cpf.IsValid(id) ? "\"cpf\":\"" + Cpf.Parse(id) + "\""
            : Cnpj.IsValid(id) ? "\"cnpj\":\"" + Cnpj.Parse(id) + "\""
            : throw Bad("payerTaxId", rule);

        /// <summary>The text, when it is one of the codes.</summary>
        public string Choice(string field, string rule, IReadOnlyList<string> codes, string text) =>
            codes.Contains(text) ? text : throw Bad(field, rule);
    }
}
