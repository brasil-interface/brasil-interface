namespace BrasilInterface;

/// <summary>Result of <see cref="CteKey.GetInfo"/>: the fields of a CT-e access key (cteKey.R6 to R8).</summary>
public sealed record CteKeyInfo(
    string Uf,
    string YearMonth,
    string Issuer,
    string Model,
    string Series,
    string Number,
    string EmissionType,
    string NumericCode,
    string CheckDigit);

/// <summary>Fields of a CT-e access key for <see cref="CteKey.Build(CteKeyInput?)"/>. All are text (cteKey.R11).</summary>
public sealed record CteKeyInput
{
    /// <summary>The IBGE code of the UF of the issuer, such as <c>35</c> (cteKey.R12).</summary>
    public required string Uf { get; init; }

    /// <summary>The month of issue, <c>YYYY-MM</c>, from 2009 (cteKey.R13).</summary>
    public required string YearMonth { get; init; }

    /// <summary>A valid CNPJ or CPF, masked or not (cteKey.R14).</summary>
    public required string Issuer { get; init; }

    /// <summary>The model: <c>57</c> (CT-e), <c>64</c> (GTV-e) or <c>67</c> (CT-e OS) (cteKey.R5).</summary>
    public required string Model { get; init; }

    /// <summary>One to three digits (cteKey.R15).</summary>
    public required string Series { get; init; }

    /// <summary>One to nine digits, not zero (cteKey.R15).</summary>
    public required string Number { get; init; }

    /// <summary>The type of emission, one the model has (cteKey.R16).</summary>
    public required string EmissionType { get; init; }

    /// <summary>The eight digits the issuer drew (cteKey.R17).</summary>
    public required string NumericCode { get; init; }
}

/// <summary>CT-e access key: the NF-e layout with a model of 57, 64 or 67 (cteKey.R1 to R17).</summary>
public static class CteKey
{
    private static readonly TransportKey Key = new(
        "cteKey",
        new Dictionary<string, string> { ["57"] = "134578", ["64"] = "1278", ["67"] = "1578" },
        2009);

    /// <summary>True when the value has 44 characters, the layout of R4, a model of R5 and the check digit of R6 right. Never throws; null gives false.</summary>
    public static bool IsValid(string? value) => Key.IsValid(value);

    /// <summary>The 44 characters in groups of four, separated by spaces (cteKey.R9). Throws <c>invalid_input</c> for the wrong shape or model; the check digit is not checked.</summary>
    public static string Format(string? value) => Key.Format(value);

    /// <summary>The 44-character canonical form (cteKey.R10). Throws <c>invalid_input</c> for the wrong shape or model; the check digit is not checked.</summary>
    public static string Parse(string? value) => Key.Parse(value);

    /// <summary>The fields of a valid key. Throws <c>invalid_input</c> for the shape or model, or <c>invalid_check_digit</c> (R6); never returns partial info.</summary>
    public static CteKeyInfo GetInfo(string? value)
    {
        string s = Key.Verified("getInfo", value);
        return new CteKeyInfo(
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

    /// <summary>Builds a key from its fields and computes the check digit (cteKey.R11). Throws <c>invalid_argument</c> for the first wrong field.</summary>
    public static string Build(CteKeyInput? fields) => Key.Build(fields is null ? null : [fields.Uf, fields.YearMonth, fields.Issuer, fields.Model, fields.Series, fields.Number, fields.EmissionType, fields.NumericCode]);
}
