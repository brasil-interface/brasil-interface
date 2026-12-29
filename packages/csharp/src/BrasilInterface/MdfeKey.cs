namespace BrasilInterface;

/// <summary>Result of <see cref="MdfeKey.GetInfo"/>: the fields of an MDF-e access key (mdfeKey.R6 to R8).</summary>
public sealed record MdfeKeyInfo(
    string Uf,
    string YearMonth,
    string Issuer,
    string Model,
    string Series,
    string Number,
    string EmissionType,
    string NumericCode,
    string CheckDigit);

/// <summary>Fields of an MDF-e access key for <see cref="MdfeKey.Build(MdfeKeyInput?)"/>. All are text (mdfeKey.R11).</summary>
public sealed record MdfeKeyInput
{
    /// <summary>The IBGE code of the UF of the issuer, such as <c>35</c> (mdfeKey.R12).</summary>
    public required string Uf { get; init; }

    /// <summary>The month of issue, <c>YYYY-MM</c>, from 2012 (mdfeKey.R13).</summary>
    public required string YearMonth { get; init; }

    /// <summary>A valid CNPJ or CPF, masked or not (mdfeKey.R14).</summary>
    public required string Issuer { get; init; }

    /// <summary>One to three digits (mdfeKey.R15): 920 to 969 for a CPF, unless the emission type is 3, and never for a CNPJ (mdfeKey.R18).</summary>
    public required string Series { get; init; }

    /// <summary>One to nine digits, not zero (mdfeKey.R15).</summary>
    public required string Number { get; init; }

    /// <summary>The type of emission: <c>1</c>, <c>2</c> or <c>3</c> (mdfeKey.R16).</summary>
    public required string EmissionType { get; init; }

    /// <summary>The eight digits the issuer drew (mdfeKey.R17).</summary>
    public required string NumericCode { get; init; }
}

/// <summary>MDF-e access key: the NF-e layout with model 58 (mdfeKey.R1 to R18).</summary>
public static class MdfeKey
{
    private static readonly TransportKey Key = new("mdfeKey", new Dictionary<string, string> { ["58"] = "123" }, 2012);

    /// <summary>True when the value has 44 characters, the layout of R4, a model of R5 and the check digit of R6 right. Never throws; null gives false.</summary>
    public static bool IsValid(string? value) => Key.IsValid(value);

    /// <summary>The 44 characters in groups of four, separated by spaces (mdfeKey.R9). Throws <c>invalid_input</c> for the wrong shape or model; the check digit is not checked.</summary>
    public static string Format(string? value) => Key.Format(value);

    /// <summary>The 44-character canonical form (mdfeKey.R10). Throws <c>invalid_input</c> for the wrong shape or model; the check digit is not checked.</summary>
    public static string Parse(string? value) => Key.Parse(value);

    /// <summary>The fields of a valid key. Throws <c>invalid_input</c> for the shape or model, or <c>invalid_check_digit</c> (R6); never returns partial info.</summary>
    public static MdfeKeyInfo GetInfo(string? value)
    {
        string s = Key.Verified("getInfo", value);
        return new MdfeKeyInfo(
            s[..2],
            $"20{s[2..4]}-{s[4..6]}",
            s[6..20],
            s[20..22],
            s[22..25],
            s[25..34],
            s[34..35],
            s[35..43],
            s[43..]);
    }

    /// <summary>Builds a key from its fields and computes the check digit (mdfeKey.R11). Throws <c>invalid_argument</c> for the first wrong field.</summary>
    public static string Build(MdfeKeyInput? fields)
    {
        if (fields is null)
        {
            return Key.Build(null);
        }

        string key = Key.Build([fields.Uf, fields.YearMonth, fields.Issuer, "58", fields.Series, fields.Number, fields.EmissionType, fields.NumericCode]);
        return SeriesFits(Cnpj.IsValid(fields.Issuer), key)
            ? key
            : throw BrasilInterfaceException.BadArgument("mdfeKey.build", "series", "mdfeKey.R18", "the series does not fit the issuer");
    }

    /// <summary>Whether the series is one of a company, or of a person: 920 to 969, or any in the emission type 3 (mdfeKey.R18).</summary>
    private static bool SeriesFits(bool company, string key)
    {
        bool reserved = key[22] == '9' && key[23] is >= '2' and <= '6';
        return company ? !reserved : reserved || key[34] == '3';
    }
}
