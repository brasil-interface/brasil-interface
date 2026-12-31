using System.Buffers;

namespace BrasilInterface;

/// <summary>Fields of an NFS-e Nacional DPS identifier for <see cref="NfseDps.BuildId(NfseDpsIdInput?)"/> (nfseDps.R3).</summary>
public sealed record NfseDpsIdInput
{
    /// <summary>Seven-digit IBGE municipality code.</summary>
    public required string MunicipalityCode { get; init; }

    /// <summary>Inscription type: <c>"1"</c> for CPF or <c>"2"</c> for CNPJ.</summary>
    public required string InscType { get; init; }

    /// <summary>Eleven-digit CPF or fourteen-character alphanumeric CNPJ.</summary>
    public required string Insc { get; init; }

    /// <summary>DPS series (1 to 5 digits, left-padded with zeros).</summary>
    public required string Series { get; init; }

    /// <summary>DPS number (1 to 15 digits, left-padded with zeros).</summary>
    public required string Number { get; init; }
}

/// <summary>Parsed fields of an NFS-e Nacional DPS identifier (TSIdDPS, nfseDps.R2).</summary>
public sealed record NfseDpsIdInfo(
    string MunicipalityCode,
    string InscType,
    string Insc,
    string Series,
    string Number);

/// <summary>National NFS-e DPS 45-character identifier (TSIdDPS, v1.01 and v1.02; nfseDps.R1 to R3).</summary>
public static class NfseDps
{
    private static readonly Shape ShapeOf = new(" ", true, Digits.AlnumUpper, [45], "nfseDps.R1");
    private static readonly SearchValues<char> AlnumUpperChars = SearchValues.Create(Digits.AlnumUpper);

    /// <summary>Whether <paramref name="value"/> is a valid 45-char NFS-e Nacional DPS identifier (nfseDps.R1).</summary>
    public static bool IsValidId(string? value) => Canonical(value) is not null;

    /// <summary>Parses a valid 45-char DPS identifier into its fields (nfseDps.R1, nfseDps.R2).</summary>
    public static NfseDpsIdInfo ParseId(string? value)
    {
        string s = Canonical(value) ?? throw Normalise.Invalid("nfseDps.parseId", value, ShapeOf);
        string municipalityCode = s[3..10];
        string inscType = s[10..11];
        string rawInsc = s[11..25];
        string insc = inscType == "1" ? rawInsc[3..] : rawInsc;
        string series = s[25..30];
        string number = s[30..45];
        return new NfseDpsIdInfo(municipalityCode, inscType, insc, series, number);
    }

    /// <summary>Builds a 45-char NFS-e Nacional DPS identifier from its fields (nfseDps.R3).</summary>
    public static string BuildId(NfseDpsIdInput? fields)
    {
        if (fields is null
            || fields.MunicipalityCode is null
            || fields.InscType is null
            || fields.Insc is null
            || fields.Series is null
            || fields.Number is null)
        {
            throw InvalidBuild("all DPS identifier fields must be strings");
        }

        string mun = Normalise.Trim(fields.MunicipalityCode);
        string tp = Normalise.Trim(fields.InscType);
        string doc = FoldAscii(Normalise.Trim(fields.Insc));
        string ser = Normalise.Trim(fields.Series);
        string num = Normalise.Trim(fields.Number);

        if (mun.Length != 7 || !AllDigits(mun))
        {
            throw InvalidBuild("invalid municipalityCode");
        }

        string paddedInsc = tp switch
        {
            "1" when doc.Length == 11 && AllDigits(doc) => $"000{doc}",
            "1" => throw InvalidBuild("invalid CPF insc"),
            "2" when doc.Length == 14 && doc.AsSpan().IndexOfAnyExcept(AlnumUpperChars) < 0 => doc,
            "2" => throw InvalidBuild("invalid CNPJ insc"),
            _ => throw InvalidBuild("invalid inscType"),
        };

        if (ser.Length is < 1 or > 5 || !AllDigits(ser) || num.Length is < 1 or > 15 || !AllDigits(num))
        {
            throw InvalidBuild("invalid series or number");
        }

        return $"DPS{mun}{tp}{paddedInsc}{ser.PadLeft(5, '0')}{num.PadLeft(15, '0')}";
    }

    private static string? Canonical(string? value) =>
        Normalise.Canonical(value, ShapeOf) is { } s && LayoutOk(s) ? s : null;

    private static bool LayoutOk(string s)
    {
        if (!s.StartsWith("DPS", StringComparison.Ordinal)
            || !AllDigits(s.AsSpan(3, 7))
            || !AllDigits(s.AsSpan(25, 20)))
        {
            return false;
        }

        return s[10] switch
        {
            '1' => s.AsSpan(11, 3).SequenceEqual("000") && AllDigits(s.AsSpan(14, 11)),
            '2' => true,
            _ => false,
        };
    }

    private static bool AllDigits(ReadOnlySpan<char> s) => s.IndexOfAnyExcept(Digits.DecimalChars) < 0;

    private static string FoldAscii(string s) => string.Create(s.Length, s, static (span, src) =>
    {
        for (int i = 0; i < src.Length; i++)
        {
            char c = src[i];
            span[i] = c is >= 'a' and <= 'z' ? (char)(c - 'a' + 'A') : c;
        }
    });

    private static BrasilInterfaceException InvalidBuild(string message) =>
        new(ErrorKind.InvalidInput, "nfseDps.buildId", "nfseDps.R3", $"nfseDps.buildId: {message}");
}
