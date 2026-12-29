using System.Globalization;
using System.Numerics;
using System.Text.RegularExpressions;

namespace BrasilInterface;

/// <summary>What <see cref="Rent.Adjust"/> returns: the adjusted rent with two places, and the factor with eight places.</summary>
public sealed record RentAdjustment(string Amount, string Factor);

/// <summary>Rent adjusted by the accumulated change of a price index, by the method of the Banco Central (rent.R1 to R8).</summary>
public static class Rent
{
    private const string FN = "rent.adjust";
    private const int FactorPlaces = 8;
    private static readonly Regex Amount = new(@"\A(?<whole>[0-9]+)(?:\.(?<cents>[0-9]{1,2}))?\z", RegexOptions.CultureInvariant);
    private static readonly Regex Rate = new(@"\A(?<sign>-?)(?<whole>[0-9]{1,3})(?:\.(?<places>[0-9]{1,10}))?\z", RegexOptions.CultureInvariant);
    /// <summary>100%, in the unit of <see cref="ParseRate"/>.</summary>
    private static readonly BigInteger One = BigInteger.Pow(10, 12);
    private static readonly BigInteger Limit = BigInteger.Pow(10, 14); // R8, in centavos

    /// <summary>
    /// The rent adjusted by the accumulated change of a price index, by the method of the Banco Central (rent.R4).
    /// <paramref name="amount"/> is the rent of today, like <c>"1500.00"</c>. <paramref name="monthlyRates"/> lists the change of each
    /// month in percent, like <c>"0.52"</c>, from 12 to 600 months; <c>bcbSgs.ipca</c> gives them for the IPCA. A fall of the index
    /// lowers the rent (rent.R7).
    /// Throws <see cref="BrasilInterfaceException"/>: invalid_argument for bad <paramref name="monthlyRates"/>, invalid_input for a bad
    /// amount, out_of_range for a rent of one trillion or more.
    /// </summary>
    public static RentAdjustment Adjust(string? amount, IReadOnlyList<string>? monthlyRates)
    {
        BigInteger factor = FactorOf(monthlyRates);
        Match match = Amount.Match(Normalise.Bounded(amount) ?? "");
        if (!match.Success)
        {
            throw new BrasilInterfaceException(ErrorKind.InvalidInput, FN, "rent.R1", $"{FN}: amount is not like 1234.5");
        }

        BigInteger today = BigInteger.Parse(
            match.Groups["whole"].Value + match.Groups["cents"].Value.PadRight(2, '0'),
            CultureInfo.InvariantCulture);
        BigInteger adjusted = Rounded(today * factor, BigInteger.Pow(10, FactorPlaces));
        if (today >= Limit || adjusted >= Limit)
        {
            throw new BrasilInterfaceException(ErrorKind.OutOfRange, FN, "rent.R8", $"{FN}: the rent is one trillion or more");
        }

        return new RentAdjustment(WithPlaces(adjusted, 2), WithPlaces(factor, FactorPlaces));
    }

    /// <summary>A monthly change of R2 in units of 0.0000000001%, or null when it is not one.</summary>
    private static BigInteger? ParseRate(string? value)
    {
        Match match = Rate.Match(value ?? "");
        if (!match.Success)
        {
            return null;
        }

        string digits = match.Groups["sign"].Value + match.Groups["whole"].Value + match.Groups["places"].Value.PadRight(10, '0');
        BigInteger rate = BigInteger.Parse(digits, CultureInfo.InvariantCulture);
        return rate > -One ? rate : null;
    }

    /// <summary>The exact product of the monthly changes (R2 to R4), rounded to eight places (R5).</summary>
    private static BigInteger FactorOf(IReadOnlyList<string>? monthlyRates)
    {
        List<BigInteger?>? rates = monthlyRates?.Select(ParseRate).ToList();
        if (rates is null || rates.Contains(null))
        {
            throw BrasilInterfaceException.BadArgument(FN, "monthlyRates", "rent.R2", "monthlyRates must be a list like 0.52");
        }

        if (rates.Count is < 12 or > 600)
        {
            throw BrasilInterfaceException.BadArgument(FN, "monthlyRates", "rent.R3", "monthlyRates must have 12 to 600 months");
        }

        BigInteger product = rates.Aggregate(BigInteger.One, (all, rate) => all * (One + rate!.Value));
        return Rounded(product * BigInteger.Pow(10, FactorPlaces), BigInteger.Pow(One, rates.Count));
    }

    /// <summary>n / d, rounded half up.</summary>
    private static BigInteger Rounded(BigInteger n, BigInteger d) => (2 * n + d) / (2 * d);

    /// <summary>A whole number of units as a decimal with <paramref name="places"/> places.</summary>
    private static string WithPlaces(BigInteger units, int places)
    {
        string text = units.ToString(CultureInfo.InvariantCulture).PadLeft(places + 1, '0');
        return $"{text[..^places]}.{text[^places..]}";
    }
}
