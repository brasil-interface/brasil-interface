using System.Text.RegularExpressions;

namespace BrasilInterface.Apis;

/// <summary>CNPJ, CPF and NF-e key checks (cnpj.R7, cpf, nfeKey), as this package does not depend on BrasilInterface.</summary>
internal static class DocumentNumbers
{
    // Checked before folding: only ASCII letters are letters here.
    private static readonly Regex Cnpj = new(@"\A[0-9A-Za-z]{12}[0-9]{2}\z", RegexOptions.CultureInvariant);
    private static readonly Regex Cpf = new(@"\A(?!([0-9])\1{10})[0-9]{11}\z", RegexOptions.CultureInvariant);
    private static readonly Regex NfeKey = new(@"\A[0-9]{6}[0-9A-Za-z]{12}[0-9]{26}\z", RegexOptions.CultureInvariant);

    /// <summary>The 14 characters of a valid CNPJ, letters included, else null.</summary>
    internal static string? CnpjOf(string? value) => Valid(Cnpj, Bare(value, " ./-"), 2, 8);

    /// <summary>The 11 digits of a valid CPF, else null.</summary>
    internal static string? CpfOf(string? value) => Valid(Cpf, Bare(value, " .-"), 2, 10);

    /// <summary>The 44 characters of a valid NF-e key, of any model, else null.</summary>
    internal static string? NfeKeyOf(string? value) => Valid(NfeKey, Bare(value, " "), 1, 8);

    /// <summary>The value without its mask, or empty when it is null or too long (C-NORM-8).</summary>
    private static string Bare(string? value, string separators) =>
        Text.WithinCap(value) ? string.Concat(Text.Trimmed(value).Where(each => !separators.Contains(each, StringComparison.Ordinal))) : "";

    /// <summary>The text in capital letters when it has the shape and its last characters are the mod-11 digits of what comes before each.</summary>
    private static string? Valid(Regex shape, string text, int digits, int cycle)
    {
        string upper = text.ToUpperInvariant();
        return shape.IsMatch(text) && Enumerable.Range(upper.Length - digits, digits).All(at => upper[at] == CheckDigit(upper[..at], cycle)) ? upper : null;
    }

    /// <summary>The mod-11 digit. Weights start at 2 on the right, and again after the cycle.</summary>
    private static char CheckDigit(string body, int cycle)
    {
        int digit = 11 - body.Reverse().Select((each, i) => (each - '0') * (i % cycle + 2)).Sum() % 11;
        return (char)('0' + (digit < 10 ? digit : 0));
    }
}
