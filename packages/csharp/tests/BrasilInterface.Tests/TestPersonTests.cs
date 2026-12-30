using System.Globalization;
using Xunit;

namespace BrasilInterface.Tests;

/// <summary>testPerson.fromSeed: the same seed gives the same person, the fields fit each other, and a bad seed is refused.</summary>
public class TestPersonTests
{
    private static readonly string[] Sexes = ["F", "M"];

    [Fact]
    public void GivesTheSamePersonForTheSameSeedAndAnotherForTheNext()
    {
        Assert.Equal(TestPerson.FromSeed(1), TestPerson.FromSeed(1));
        Assert.NotEqual(TestPerson.FromSeed(1), TestPerson.FromSeed(2));
    }

    [Fact]
    public void GivesFieldsThatFitEachOther()
    {
        for (long seed = 1; seed <= 500; seed++)
        {
            FakePerson person = TestPerson.FromSeed(seed);
            Assert.True(Cpf.IsValid(person.Cpf));
            Assert.True(Phone.IsValidMobile(person.Phone));
            Assert.Equal(person.Uf, Cep.GetState(person.Cep).Uf);
            Assert.Equal(person.City, Municipality.GetByCode(person.MunicipalityCode)?.Name);
            Assert.Equal(person.Uf, Municipality.GetByCode(person.MunicipalityCode)?.Uf);
            Assert.Equal(person.MotherName.Split(' ')[1], person.Name.Split(' ')[1]);
            Assert.Contains(person.Sex, Sexes);
            Assert.InRange(int.Parse(person.BirthDate[..4], CultureInfo.InvariantCulture), 1950, 2004);
            Assert.EndsWith($".{seed}@example.com", person.Email, StringComparison.Ordinal);
            Assert.InRange(int.Parse(person.Number, CultureInfo.InvariantCulture), 1, 9999);
            Assert.Equal("Rua de Teste", person.Street);
            Assert.Equal("Bairro de Teste", person.Neighborhood);
        }
    }

    [Fact]
    public void RefusesASeedThatIsNotAWholeNumberFromOneTo2147483646()
    {
        foreach (long seed in new long[] { 0, 2_147_483_647, -1 })
        {
            BrasilInterfaceException e = Assert.Throws<BrasilInterfaceException>(() => TestPerson.FromSeed(seed));
            Assert.Equal(ErrorKind.InvalidInput, e.Kind);
            Assert.Equal("testPerson.R1", e.Rule);
        }
    }
}
