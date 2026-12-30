using System.Buffers;

namespace BrasilInterface;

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
    public static string BuildId(
        string? municipalityCode,
        string? inscType,
        string? insc,
        string? series,
        string? number)
    {
        if (municipalityCode is null || inscType is null || insc is null || series is null || number is null)
        {
            throw InvalidBuild("all DPS identifier fields must be strings");
        }

        string mun = Normalise.Trim(municipalityCode);
        string tp = Normalise.Trim(inscType);
        string doc = FoldAscii(Normalise.Trim(insc));
        string ser = Normalise.Trim(series);
        string num = Normalise.Trim(number);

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
