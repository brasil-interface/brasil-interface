using System.Linq;

namespace BrasilInterface;

/// <summary>Brazilian phone number under the Anatel plan: a DDD and a fixed (8 digits), mobile or SCM (9 digits) subscriber.</summary>
public static class Phone
{
    private static readonly Shape ShapeOf = new("()- ", false, Digits.Decimal, [10, 11], "phone.R1", new Steps("phone.R2", "phone.R1", "phone.R1"));
    private static readonly string[] Ddds = [.. Data.PhoneAreaCodes.Keys];
    private const string Landline = "landline";
    private const string Mobile = "mobile";
    private const string FixedMask = "dd dddd-dddd";
    private const string MobileMask = "dd ddddd-dddd";

    /// <summary>Options of <see cref="IsValid(string?, IsValidOptions?)"/>.</summary>
    public sealed record IsValidOptions
    {
        /// <summary>An ISO date: only the prefixes that hold on that day count (R19). Null: valid before or after 1 March 2027.</summary>
        public string? AsOf { get; init; }
    }

    /// <summary>Options of <see cref="IsValidLandline(string?, IsValidLandlineOptions?)"/>.</summary>
    public sealed record IsValidLandlineOptions
    {
        /// <summary>An ISO date: only the prefixes that hold on that day count (R19). Null: valid before or after 1 March 2027.</summary>
        public string? AsOf { get; init; }
    }

    /// <summary>Options of <see cref="IsValidMobile(string?, IsValidMobileOptions?)"/>.</summary>
    public sealed record IsValidMobileOptions
    {
        /// <summary>An ISO date: only the prefixes that hold on that day count (R19). Null: valid before or after 1 March 2027.</summary>
        public string? AsOf { get; init; }
    }

    /// <summary>Options of <see cref="Generate(GenerateOptions?)"/>.</summary>
    public sealed record GenerateOptions
    {
        /// <summary>Mask the generated number as DD 9NNNN-NNNN.</summary>
        public bool Formatted { get; init; }
    }

    /// <summary>True when the value is a phone number: a DDD from the table and a valid subscriber (R1-R6), before or after 1 March 2027 (R17).</summary>
    public static bool IsValid(string? value) => IsValid(value, null);

    /// <summary>True when the value is a phone number: a DDD from the table and a valid subscriber (R1-R6), on the day AsOf when given (R19). Throws invalid_argument when AsOf is not an ISO date.</summary>
    public static bool IsValid(string? value, IsValidOptions? options) => ValidKind("phone.isValid", value, options?.AsOf) is not null;

    /// <summary>True when the value is a valid fixed number (R13), before or after 1 March 2027 (R17).</summary>
    public static bool IsValidLandline(string? value) => IsValidLandline(value, null);

    /// <summary>True when the value is a valid fixed number (R13), on the day AsOf when given (R19). Throws invalid_argument when AsOf is not an ISO date.</summary>
    public static bool IsValidLandline(string? value, IsValidLandlineOptions? options) => ValidKind("phone.isValidLandline", value, options?.AsOf) == Landline;

    /// <summary>True when the value is a valid mobile number (R14), before or after 1 March 2027 (R17).</summary>
    public static bool IsValidMobile(string? value) => IsValidMobile(value, null);

    /// <summary>True when the value is a valid mobile number (R14), on the day AsOf when given (R19). Throws invalid_argument when AsOf is not an ISO date.</summary>
    public static bool IsValidMobile(string? value, IsValidMobileOptions? options) => ValidKind("phone.isValidMobile", value, options?.AsOf) == Mobile;

    /// <summary>True when the value is a CNG service number: 10 digits after trim and separators, series 300, 303, 500, 800 or 900 (R15). No DDD check (R16).</summary>
    public static bool IsValidService(string? value) =>
        Normalise.Canonical(value, ShapeOf) is { Length: 10 } s && s[..3] is "300" or "303" or "500" or "800" or "900";

    /// <summary>The number as DD NNNN-NNNN (fixed) or DD NNNNN-NNNN (9 digits); checks the shape and the subscriber, not the DDD (R10).</summary>
    public static string Format(string? value)
    {
        string s = ShapeOk("phone.format", value);
        return Digits.Mask(s.Length == 10 ? FixedMask : MobileMask, s);
    }

    /// <summary>The canonical form (digits only, DDD and subscriber) of a value that passes the shape and subscriber checks of Format, without the DDD check (R11).</summary>
    public static string Parse(string? value) => ShapeOk("phone.parse", value);

    /// <summary>Removes a leading +55 and the blanks after it (R9). Any other value comes back trimmed and unchanged.</summary>
    public static string RemoveInternationalDialingCode(string? value)
    {
        string? t = Normalise.Bounded(value);
        if (t is null or "")
        {
            throw Nine("phone.removeInternationalDialingCode", "value is empty, not a string, or over 256 code points");
        }

        if (!t.StartsWith("+55", StringComparison.Ordinal))
        {
            return t;
        }

        string rest = Normalise.Trim(t[3..]);
        return rest.Length == 0 ? throw Nine("phone.removeInternationalDialingCode", "nothing after +55") : rest;
    }

    /// <summary>Test data only: a generated phone number can belong to a real person.</summary>
    public static string Generate() => Generate(new GenerateOptions());

    /// <summary>Test data only: a generated phone number can belong to a real person. A random DDD, then a mobile subscriber starting with 9.</summary>
    public static string Generate(GenerateOptions? options)
    {
        options ??= new GenerateOptions();
        string s = Ddds[Digits.SystemRandom(Ddds.Length)] + "9" + Digits.RandomChars(8, Digits.Decimal, Digits.SystemRandom);
        return options.Formatted ? Digits.Mask(MobileMask, s) : s;
    }

    /// <summary>The kind of subscriber of a canonical number, or null when no prefix fits (R4, R5, R18). Only the prefixes that hold on the date count, or every prefix without one (R17).</summary>
    private static string? KindOf(string s, string? date) =>
        Data.PhoneSubscribers.FirstOrDefault(row =>
            row.Kind == Landline == (s.Length == 10)
            && s.AsSpan(2).StartsWith(row.Prefix, StringComparison.Ordinal)
            && (date is null || (string.CompareOrdinal(row.ValidFrom ?? date, date) <= 0 && string.CompareOrdinal(date, row.ValidUntil ?? date) <= 0)))?.Kind;

    /// <summary>The kind of subscriber of a valid number (a DDD from the table and a prefix that holds), or null. Checks the date first (R19).</summary>
    private static string? ValidKind(string function, string? value, string? asOf)
    {
        if (asOf is not null && IsoDate.ParseDay(asOf) is null)
        {
            throw BrasilInterfaceException.BadArgument(function, "asOf", "C-OPT-2", "asOf is not an ISO date");
        }

        return Normalise.Canonical(value, ShapeOf) is { } s && Data.PhoneAreaCodes.ContainsKey(s[..2]) ? KindOf(s, asOf) : null;
    }

    /// <summary>The canonical form of a value that passes the shape and the subscriber rule (R4, R5, R18). Throws invalid_input otherwise.</summary>
    private static string ShapeOk(string function, string? value)
    {
        string s = Shaped(function, value);
        if (KindOf(s, null) is null)
        {
            throw new BrasilInterfaceException(
                ErrorKind.InvalidInput,
                function,
                s.Length == 11 ? "phone.R4" : "phone.R5",
                $"{function}: subscriber shape is wrong");
        }

        return s;
    }

    /// <summary>The canonical form, or invalid_input naming the rule the value breaks (a symbol such as + is phone.R2).</summary>
    private static string Shaped(string function, string? value) => Normalise.Require(function, value, ShapeOf);

    private static BrasilInterfaceException Nine(string function, string reason) =>
        new(ErrorKind.InvalidInput, function, "phone.R9", $"{function}: {reason}");
}
