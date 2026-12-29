using System.Text;
using System.Text.RegularExpressions;

namespace BrasilInterface;

/// <summary>A CPF or CNPJ that <see cref="DocumentScan.Find"/> found: its type (<c>cpf</c> or <c>cnpj</c>), its canonical value, and its place in code points.</summary>
public sealed record DocumentMatch(string Type, string Value, int Start, int End);

/// <summary>The CPFs and CNPJs of a text: <see cref="Find"/> lists them, <see cref="Mask"/> covers them (documentScan.R1 to R10).</summary>
public static class DocumentScan
{
    private const int MaxCodePoints = 1_000_000; // documentScan.R1
    private const string CnpjMask = "**.***.***/****-**"; // documentScan.R9: no source gives a CNPJ mask, so nothing shows (DEC-403)

    // documentScan.R2 to R4: a CNPJ (group 1) or a CPF, each printed separator optional, with no ASCII letter or digit next to it.
    private static readonly Regex Candidate = new(
        @"(?<![0-9A-Za-z])(?:([0-9A-Za-z]{2}\.?[0-9A-Za-z]{3}\.?[0-9A-Za-z]{3}/?[0-9A-Za-z]{4}-?[0-9]{2})|[0-9]{3}\.?[0-9]{3}\.?[0-9]{3}-?[0-9]{2})(?![0-9A-Za-z])",
        RegexOptions.CultureInvariant);

    /// <summary>A candidate that counts, with its place as UTF-16 indices.</summary>
    private sealed record Found(string Type, string Value, int From, int To);

    /// <summary>
    /// Lists the valid CPFs and CNPJs in a text, in text order. A document written in another form, such as with spaces, is
    /// not found, and about 1 in 100 other 11-digit numbers passes as a CPF.
    /// Throws <see cref="BrasilInterfaceException"/> (<c>invalid_input</c>) for a value that is not text or is over 1,000,000 code points.
    /// </summary>
    public static IReadOnlyList<DocumentMatch> Find(string? text)
    {
        string s = TextOf("documentScan.find", text);
        var matches = new List<DocumentMatch>();
        int at = 0; // UTF-16 index up to which the code points are counted
        int position = 0; // code points before at
        foreach (Found f in Scan(s))
        {
            int start = position + CodePoints(s, at, f.From);
            position = start + CodePoints(s, f.From, f.To);
            at = f.To;
            matches.Add(new DocumentMatch(f.Type, f.Value, start, position));
        }

        return matches;
    }

    /// <summary>
    /// Returns the text with each valid CPF as <c>***.ddd.ddd-**</c> and each valid CNPJ as <c>**.***.***/****-**</c>. The rest
    /// does not change. Throws <see cref="BrasilInterfaceException"/> (<c>invalid_input</c>) as <see cref="Find"/> does.
    /// </summary>
    public static string Mask(string? text)
    {
        string s = TextOf("documentScan.mask", text);
        var sb = new StringBuilder(s.Length);
        int at = 0;
        foreach (Found f in Scan(s))
        {
            sb.Append(s, at, f.From - at);
            sb.Append(f.Type == "cpf" ? Cpf.Format(f.Value, new Cpf.FormatOptions { Obfuscate = true }) : CnpjMask);
            at = f.To;
        }

        return sb.Append(s, at, s.Length - at).ToString();
    }

    /// <summary>The text itself when it is text of at most 1,000,000 code points (documentScan.R1).</summary>
    private static string TextOf(string function, string? text)
    {
        if (text is null)
        {
            throw Refuse(function, "value is not a string");
        }

        if (CodePoints(text, 0, text.Length) > MaxCodePoints)
        {
            throw Refuse(function, "text is over 1,000,000 code points");
        }

        if (!Text.IsWellFormed(text))
        {
            throw Refuse(function, "text has a lone surrogate");
        }

        return text;
    }

    private static BrasilInterfaceException Refuse(string function, string problem) =>
        new(ErrorKind.InvalidInput, function, "documentScan.R1", $"{function}: {problem}");

    /// <summary>The candidates that count, left to right (R5, R6): a CNPJ is tried before a CPF at each position.</summary>
    private static List<Found> Scan(string s)
    {
        var found = new List<Found>();
        int at = 0;
        for (Match m = Candidate.Match(s, 0); m.Success; m = Candidate.Match(s, at))
        {
            bool cnpj = m.Groups[1].Success;
            string value = cnpj ? Cnpj.Parse(m.Value) : Cpf.Parse(m.Value);
            if ((cnpj ? Cnpj.IsValid(value) : Cpf.IsValid(value)) && value.Any(c => c != '0'))
            {
                found.Add(new Found(cnpj ? "cnpj" : "cpf", value, m.Index, m.Index + m.Length));
                at = m.Index + m.Length;
            }
            else
            {
                at = m.Index + 1;
            }
        }

        return found;
    }

    /// <summary>The code points from one UTF-16 index to another. A low surrogate ends a pair its high surrogate began, so it is not counted.</summary>
    internal static int CodePoints(string s, int from, int to)
    {
        int count = 0;
        for (int i = from; i < to; i++)
        {
            if (!char.IsLowSurrogate(s[i]))
            {
                count++;
            }
        }

        return count;
    }
}
