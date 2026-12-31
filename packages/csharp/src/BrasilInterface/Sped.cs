using System.Globalization;
using System.Text.RegularExpressions;

namespace BrasilInterface;

/// <summary>One structural issue found in a SPED EFD file.</summary>
public sealed record SpedIssue(int Line, string Register, string Code, string Message);

/// <summary>Result of <see cref="Sped.CheckStructure"/>.</summary>
public sealed record SpedCheckResult(bool Valid, int LineCount, IReadOnlyList<SpedIssue> Issues);

/// <summary>Offline structural checks for pipe-delimited SPED EFD text files (sped.R1 to R7).</summary>
public static class Sped
{
    private const string Fn = "sped.checkStructure";

    private static readonly Regex RegRe = new(@"\A[0-9A-Z]{4}\z", RegexOptions.CultureInvariant);
    private static readonly Regex DigitsRe = new(@"\A[0-9]+\z", RegexOptions.CultureInvariant);
    private static readonly Regex Date8Re = new(@"\A([0-9]{2})([0-9]{2})([0-9]{4})\z", RegexOptions.CultureInvariant);

    private sealed record ParsedLine(int LineNo, string Register, string[] Fields);

    /// <summary>Checks the envelope structure and line/register counts of a pipe-delimited SPED EFD file.</summary>
    public static SpedCheckResult CheckStructure(string? value)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            throw new BrasilInterfaceException(ErrorKind.InvalidInput, Fn, "sped.R1", $"{Fn}: SPED content must be a non-empty string");
        }

        string normalized = value.Replace("\r\n", "\n", StringComparison.Ordinal);
        if (normalized.EndsWith('\n'))
        {
            normalized = normalized[..^1];
        }

        string[] lines = normalized.Split('\n');
        int lineCount = lines.Length;
        var issues = new List<SpedIssue>();
        var counts = new Dictionary<string, int>(StringComparer.Ordinal);
        var blockCounts = new Dictionary<char, int>();
        var parsed = new List<ParsedLine>(lineCount);

        for (int i = 0; i < lineCount; i++)
        {
            string raw = lines[i];
            int lineNo = i + 1;
            if (!raw.StartsWith('|') || !raw.EndsWith('|') || raw.Length < 2)
            {
                issues.Add(new SpedIssue(lineNo, string.Empty, "bad_framing", "line must start and end with '|'"));
                continue;
            }

            string[] fields = raw[1..^1].Split('|');
            string reg = fields[0];
            if (!RegRe.IsMatch(reg))
            {
                issues.Add(new SpedIssue(lineNo, reg, "bad_register", $"invalid register code: {reg}"));
                continue;
            }

            counts[reg] = counts.TryGetValue(reg, out int current) ? current + 1 : 1;
            char blk = reg[0];
            blockCounts[blk] = blockCounts.TryGetValue(blk, out int blkCurrent) ? blkCurrent + 1 : 1;

            parsed.Add(new ParsedLine(lineNo, reg, fields));
        }

        ParsedLine? first = parsed.Count > 0 ? parsed[0] : null;
        if (first is null || first.LineNo != 1 || first.Register != "0000")
        {
            issues.Add(new SpedIssue(1, first?.Register ?? string.Empty, "missing_opening", "first line must be register 0000"));
        }

        ParsedLine? last = parsed.Count > 0 ? parsed[^1] : null;
        if (last is null || last.LineNo != lineCount || last.Register != "9999")
        {
            issues.Add(new SpedIssue(lineCount, last?.Register ?? string.Empty, "missing_closing", "last line must be register 9999"));
        }

        CheckRows(parsed, counts, blockCounts, lineCount, issues);
        return new SpedCheckResult(issues.Count == 0, lineCount, issues);
    }

    private static void CheckRows(
        List<ParsedLine> parsed,
        Dictionary<string, int> counts,
        Dictionary<char, int> blockCounts,
        int lineCount,
        List<SpedIssue> issues)
    {
        var seen9900 = new HashSet<string>(StringComparer.Ordinal);
        bool has9900 = counts.TryGetValue("9900", out int count9900) && count9900 > 0;

        foreach (ParsedLine row in parsed)
        {
            if (row.Register == "0000")
            {
                CheckDateRange(row, issues);
            }
            else if (row.Register == "9900")
            {
                CheckRegisterCount(row, counts, seen9900, issues);
            }
            else if (row.Register.EndsWith("990", StringComparison.Ordinal))
            {
                char blk = row.Register[0];
                int actual = blockCounts[blk];
                string code = row.Register == "9990" ? "block9_count_mismatch" : "block_count_mismatch";
                CheckCount(row, code, $"block {blk} count mismatch", actual, issues);
            }
            else if (row.Register == "9999")
            {
                CheckCount(row, "line_count_mismatch", "line count mismatch", lineCount, issues);
            }
        }

        if (has9900)
        {
            foreach (string reg in counts.Keys.Order(StringComparer.Ordinal))
            {
                if (!seen9900.Contains(reg))
                {
                    issues.Add(new SpedIssue(0, reg, "missing_register_count", $"missing 9900 count for register {reg}"));
                }
            }
        }
    }

    private static void CheckDateRange(ParsedLine row, List<SpedIssue> issues)
    {
        string dtIniRaw = Field(row.Fields, 3);
        string dtFinRaw = Field(row.Fields, 4);
        if (!Date8Re.IsMatch(dtIniRaw) || !Date8Re.IsMatch(dtFinRaw))
        {
            return;
        }

        int? ini = ParseDdmmyyyy(dtIniRaw);
        int? fin = ParseDdmmyyyy(dtFinRaw);
        if (ini is null || fin is null)
        {
            issues.Add(new SpedIssue(row.LineNo, "0000", "invalid_date_range", "invalid DT_INI or DT_FIN date"));
        }
        else if (ini > fin)
        {
            issues.Add(new SpedIssue(row.LineNo, "0000", "invalid_date_range", "DT_INI is after DT_FIN"));
        }
    }

    private static void CheckRegisterCount(
        ParsedLine row,
        Dictionary<string, int> counts,
        HashSet<string> seen9900,
        List<SpedIssue> issues)
    {
        string target = Field(row.Fields, 1);
        string declaredRaw = Field(row.Fields, 2);
        if (!seen9900.Add(target))
        {
            issues.Add(new SpedIssue(row.LineNo, "9900", "duplicate_register_count", $"duplicate 9900 count for register {target}"));
        }

        int actual = counts.TryGetValue(target, out int n) ? n : 0;
        long declared = ParseDeclared(declaredRaw);
        if (declared != actual)
        {
            issues.Add(new SpedIssue(
                row.LineNo,
                "9900",
                "register_count_mismatch",
                $"register {target} count mismatch: declared {declaredRaw}, actual {actual}"));
        }
    }

    private static void CheckCount(ParsedLine row, string code, string label, int actual, List<SpedIssue> issues)
    {
        string declaredRaw = Field(row.Fields, 1);
        long declared = ParseDeclared(declaredRaw);
        if (declared != actual)
        {
            issues.Add(new SpedIssue(row.LineNo, row.Register, code, $"{label}: declared {declaredRaw}, actual {actual}"));
        }
    }

    private static string Field(string[] fields, int index) => index < fields.Length ? fields[index] : string.Empty;

    private static long ParseDeclared(string raw) =>
        DigitsRe.IsMatch(raw) && long.TryParse(raw, NumberStyles.None, CultureInfo.InvariantCulture, out long value)
            ? value
            : -1;

    private static int? ParseDdmmyyyy(string s)
    {
        Match m = Date8Re.Match(s);
        int d = int.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture);
        int mo = int.Parse(m.Groups[2].Value, CultureInfo.InvariantCulture);
        int y = int.Parse(m.Groups[3].Value, CultureInfo.InvariantCulture);
        if (y < 1 || mo < 1 || mo > 12 || d < 1 || d > DateTime.DaysInMonth(y, mo))
        {
            return null;
        }

        return y * 10000 + mo * 100 + d;
    }
}
