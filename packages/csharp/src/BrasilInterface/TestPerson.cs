using System.Globalization;

namespace BrasilInterface;

/// <summary>
/// What <see cref="TestPerson.FromSeed"/> returns: the name, the birth date, the CPF, the email, the phone and the address, which fit
/// each other. Every field is invented. Test data only.
/// </summary>
public sealed record FakePerson(
    string Name,
    string Sex,
    string BirthDate,
    string MotherName,
    string Cpf,
    string Email,
    string Phone,
    string Street,
    string Number,
    string Neighborhood,
    string City,
    string MunicipalityCode,
    string Uf,
    string Cep);

/// <summary>Creates an invented person for tests, from a seed (testPerson.R1 to R11). Test data only.</summary>
public static class TestPerson
{
    private const string FN = "testPerson.fromSeed";
    private const long Modulus = 2_147_483_647;

    /// <summary>
    /// Creates an invented person for tests, whose fields fit each other. <b>Test data only</b>: the CPF, the phone and the name can match
    /// those of a real person. The same <paramref name="seed"/>, a whole number from 1 to 2147483646, gives the same person in every
    /// language of the library.
    /// Throws <see cref="BrasilInterfaceException"/> (invalid_input) for any other seed.
    /// </summary>
    public static FakePerson FromSeed(long seed)
    {
        if (seed is < 1 or >= Modulus)
        {
            throw new BrasilInterfaceException(
                ErrorKind.InvalidInput,
                FN,
                "testPerson.R1",
                $"{FN}: seed must be a whole number from 1 to 2147483646");
        }

        var draws = new Draws(seed);
        IReadOnlyList<string> female = Data.TestPersonNames["female"];
        IReadOnlyList<string> male = Data.TestPersonNames["male"];
        IReadOnlyList<string> family = Data.TestPersonNames["family"];

        // The order of the draws is part of the contract (R2).
        string sex = draws.Draw(2) == 0 ? "F" : "M";
        string first = Pick(sex == "F" ? female : male, draws);
        int i = draws.Draw(family.Count);
        string last = family[(i + 1 + draws.Draw(family.Count - 1)) % family.Count];
        string motherName = $"{Pick(female, draws)} {family[i]}";
        int year = 1950 + draws.Draw(55);
        int month = 1 + draws.Draw(12);
        int day = 1 + draws.Draw(28);
        TestPersonPlacesRow place = Data.TestPersonPlaces[draws.Draw(Data.TestPersonPlaces.Count)];
        string cpf = CpfOf(place.CpfRegion, draws);
        string phone = $"{place.Ddd}9{Padded(draws.Draw(100_000_000), 8)}";
        int cepStart = int.Parse(place.CepStart, CultureInfo.InvariantCulture);
        int cepEnd = int.Parse(place.CepEnd, CultureInfo.InvariantCulture);
        string cep = Padded(cepStart + draws.Draw(cepEnd - cepStart + 1), 8);
        int number = 1 + draws.Draw(9999);
        return new FakePerson(
            $"{first} {family[i]} {last}",
            sex,
            $"{year}-{Padded(month, 2)}-{Padded(day, 2)}",
            motherName,
            cpf,
            LowerAscii($"{first}.{last}.{seed}@example.com"),
            phone,
            "Rua de Teste",
            number.ToString(CultureInfo.InvariantCulture),
            "Bairro de Teste",
            place.City,
            place.MunicipalityCode,
            place.Uf,
            cep);
    }

    /// <summary>The draws of a seed (R2): each <see cref="Draw"/> is the next whole number from 0 to n - 1.</summary>
    private sealed class Draws
    {
        private long _state;

        internal Draws(long seed)
        {
            _state = seed;
            Draw(1);
            Draw(1);
        }

        internal int Draw(int n)
        {
            _state = _state * 48_271 % Modulus;
            return (int)(_state % n);
        }
    }

    /// <summary>The item of a list that the next draw picks.</summary>
    private static string Pick(IReadOnlyList<string> list, Draws draws) => list[draws.Draw(list.Count)];

    /// <summary>A CPF whose ninth digit is the fiscal region. The first digit skips the region, so the digits are never all the same (R7).</summary>
    private static string CpfOf(string region, Draws draws)
    {
        int first = draws.Draw(9);
        int start = first + (first >= int.Parse(region, CultureInfo.InvariantCulture) ? 1 : 0);
        return WithCheckDigit(WithCheckDigit($"{start}{Padded(draws.Draw(10_000_000), 7)}{region}"));
    }

    /// <summary>The digits with their next check digit: mod 11 of the weighted sum, the weights from the length + 1 down to 2 (cpf.R3, cpf.R4).</summary>
    private static string WithCheckDigit(string digits)
    {
        int[] weights = Enumerable.Range(0, digits.Length).Select(i => digits.Length + 1 - i).ToArray();
        return digits + Digits.Digit(Digits.Mod11(Digits.WeightedSum(digits, weights)));
    }

    private static string Padded(int n, int length) => n.ToString($"D{length}", CultureInfo.InvariantCulture);

    /// <summary>The text with its ASCII letters in lower case, whatever the locale (the names are ASCII).</summary>
    private static string LowerAscii(string s) =>
        new string(s.Select(c => c is >= 'A' and <= 'Z' ? (char)(c - 'A' + 'a') : c).ToArray());
}
