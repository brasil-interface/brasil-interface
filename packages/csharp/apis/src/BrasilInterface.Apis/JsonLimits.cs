using System.Text.RegularExpressions;

namespace BrasilInterface.Apis;

/// <summary>The checks of a JSON body before it is parsed: its nesting, its numbers and its escapes (DEC-800, DEC-801).</summary>
internal static class JsonLimits
{
    /// <summary>The levels of lists and objects a body may have (DEC-800).</summary>
    internal const int MaxDepth = 100;
    private const int MaxNumber = 10_000;

    private static readonly Regex Surrogate = new(@"\\u[dD][89a-fA-F]", RegexOptions.CultureInvariant);

    // An escape: a surrogate pair, a surrogate alone (the group), or any other.
    private static readonly Regex Escape = new(@"\\(?:u[dD][89abAB][0-9a-fA-F]{2}\\u[dD][c-fC-F][0-9a-fA-F]{2}|(?<alone>u[dD][89a-fA-F])|.)", RegexOptions.CultureInvariant | RegexOptions.Singleline);

    /// <summary>Whether a body may be parsed. It does not say that the body is JSON.</summary>
    internal static bool Readable(string text) => WithinLimits(text) && !HasLoneSurrogate(text);

    private static bool HasLoneSurrogate(string text)
    {
        if (!Surrogate.IsMatch(text))
        {
            return false;
        }

        Match match = Escape.Match(text);
        while (match.Success && !match.Groups["alone"].Success)
        {
            match = match.NextMatch();
        }

        return match.Success;
    }

    private static bool WithinLimits(string text)
    {
        int depth = 0;
        int number = 0;
        int at = 0;
        while (at < text.Length)
        {
            char c = text[at];
            number = c is (>= '0' and <= '9') or '-' or '+' or '.' or 'e' or 'E' ? number + 1 : 0;
            depth += c is '[' or '{' ? 1 : c is ']' or '}' ? -1 : 0;
            if (depth > MaxDepth || number > MaxNumber)
            {
                return false;
            }

            at = c == '"' ? StringEnd(text, at + 1) : at + 1;
        }

        return true;
    }

    /// <summary>The index after the string whose text starts at an index, or the end of a text that never closes it.</summary>
    private static int StringEnd(string text, int at)
    {
        while (at < text.Length && text[at] != '"')
        {
            at += text[at] == '\\' ? 2 : 1;
        }

        return at + 1;
    }
}
