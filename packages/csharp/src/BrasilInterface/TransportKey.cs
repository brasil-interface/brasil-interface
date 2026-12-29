using System.Globalization;
using System.Text.RegularExpressions;

namespace BrasilInterface;

/// <summary>
/// The access key of a transport document (CT-e, MDF-e): the NF-e layout and check digit, with the models, the first
/// year and the emission types of one document (cteKey and mdfeKey, R1 to R17). <c>domain</c> is the spec prefix.
/// </summary>
internal sealed class TransportKey(string domain, IReadOnlyDictionary<string, string> models, int firstYear)
{
    private const string MaskPattern = "dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd";
    private static readonly Shape ShapeOf = new(" ", true, Digits.AlnumUpper, [44]);
    private static readonly string[] FieldNames = ["uf", "yearMonth", "issuer", "model", "series", "number", "emissionType", "numericCode"];
    private static readonly string[] FieldRules = ["R12", "R13", "R14", "R5", "R15", "R15", "R16", "R17"];

    // Each pattern is anchored with \A and \z, so a trailing newline is not allowed.
    private static readonly Regex Uf = new(@"\A(?:1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])\z");
    private static readonly Regex YearMonth = new(@"\A20[0-9]{2}-(?:0[1-9]|1[0-2])\z");
    private static readonly Regex PaddedCpf = new(@"\A000[0-9]{11}\z");
    private static readonly Regex Zeros = new(@"\A0+\z");
    private static readonly Regex Series = new(@"\A[0-9]{1,3}\z");
    private static readonly Regex Number = new(@"\A(?!0+\z)[0-9]{1,9}\z");
    private static readonly Regex NumericCode = new(@"\A[0-9]{8}\z");

    /// <summary>True when the value has 44 characters, the layout of R4, a model of R5 and the check digit of R6 right.</summary>
    public bool IsValid(string? value) => Canonical(value) is { } s && CheckOk(s);

    /// <summary>The 44 characters in groups of four, separated by spaces (R9). The check digit is not checked.</summary>
    public string Format(string? value) => Digits.Mask(MaskPattern, Require("format", value));

    /// <summary>The 44-character canonical form (R10). The check digit is not checked.</summary>
    public string Parse(string? value) => Require("parse", value);

    /// <summary>The canonical form of a key whose check digit is right (R6). Raises invalid_input for the shape, else invalid_check_digit.</summary>
    public string Verified(string verb, string? value)
    {
        string s = Require(verb, value);
        return CheckOk(s) ? s : throw new BrasilInterfaceException(ErrorKind.InvalidCheckDigit, Fn(verb), Rule("R6"), $"{Fn(verb)}: check digit does not match");
    }

    /// <summary>
    /// Builds the key from its fields, in key order (R11). A null list is a null record. The first field that is
    /// missing or wrong throws invalid_argument with its rule and its spec name.
    /// </summary>
    public string Build(string?[]? fields)
    {
        if (fields is null)
        {
            throw BrasilInterfaceException.BadArgument(Fn("build"), "fields", Rule("R11"), "fields must be an object");
        }

        string body = string.Empty;
        for (int i = 0; i < FieldNames.Length; i++)
        {
            string? text = fields[i] is { } value ? Read(i, value, body) : null;
            if (text is null)
            {
                string rule = fields[i] is null ? "R11" : FieldRules[i];
                throw BrasilInterfaceException.BadArgument(Fn("build"), FieldNames[i], Rule(rule), $"bad {FieldNames[i]}");
            }

            body += text;
        }

        return body + Digits.KeyCheckDigit(body);
    }

    /// <summary>The characters a field of build takes into the key, or null when it breaks its rule. <c>body</c> holds the fields before it.</summary>
    private string? Read(int field, string value, string body) => field switch
    {
        0 => Uf.IsMatch(value) ? value : null,
        1 => YearMonth.IsMatch(value) && int.Parse(value[..4], CultureInfo.InvariantCulture) >= firstYear ? value[2..4] + value[5..] : null,
        2 => Issuer(value),
        3 => models.ContainsKey(value) ? value : null,
        4 => Series.IsMatch(value) ? value.PadLeft(3, '0') : null,
        5 => Number.IsMatch(value) ? value.PadLeft(9, '0') : null,
        6 => value.Length == 1 && models[body[20..22]].AsSpan().Contains(value[0]) ? value : null,
        _ => NumericCode.IsMatch(value) ? value : null,
    };

    /// <summary>The 14 characters of an issuer: a CNPJ, or a CPF after three zeros. Null when it is neither, or all zeros (R14).</summary>
    private static string? Issuer(string value)
    {
        if (Cnpj.IsValid(value))
        {
            string company = Cnpj.Parse(value);
            return Zeros.IsMatch(company) ? null : company;
        }

        string person = PaddedCpf.IsMatch(value) ? value[3..] : value;
        return Cpf.IsValid(person) ? "000" + Cpf.Parse(person) : null;
    }

    /// <summary>The canonical form with the layout of R4 and a model of R5, else null. Never throws.</summary>
    private string? Canonical(string? value) =>
        Normalise.Canonical(value, ShapeOf) is { } s && LayoutOk(s) && models.ContainsKey(s[20..22]) ? s : null;

    /// <summary>Positions 1-6 and 19-44 are digits (R4). Positions 7-18 may be letters, folded by the shape (R3).</summary>
    private static bool LayoutOk(string s) =>
        s.AsSpan(0, 6).IndexOfAnyExcept(Digits.DecimalChars) < 0 && s.AsSpan(18).IndexOfAnyExcept(Digits.DecimalChars) < 0;

    /// <summary>Whether position 44 is the check digit of the first 43 characters (R6).</summary>
    private static bool CheckOk(string s) => s[43] == Digits.KeyCheckDigit(s[..43]);

    private string Require(string verb, string? value) =>
        Canonical(value) ?? throw new BrasilInterfaceException(ErrorKind.InvalidInput, Fn(verb), BrokenRule(value), $"{Fn(verb)}: value has the wrong shape");

    /// <summary>The rule a value of the wrong shape breaks: a symbol (R2), then the length (R1), then the layout (R4), else the model (R5).</summary>
    private string BrokenRule(string? value)
    {
        if (Normalise.Bounded(value) is not { } trimmed)
        {
            return Rule("R1");
        }

        string s = Normalise.Folded(trimmed, ShapeOf);
        if (s.Any(c => !char.IsAsciiLetterOrDigit(c)))
        {
            return Rule("R2");
        }

        return s.Length != 44 ? Rule("R1") : Rule(LayoutOk(s) ? "R5" : "R4");
    }

    private string Fn(string verb) => $"{domain}.{verb}";

    private string Rule(string id) => $"{domain}.{id}";
}
