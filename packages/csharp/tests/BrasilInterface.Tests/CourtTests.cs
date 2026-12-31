using Xunit;

namespace BrasilInterface.Tests;

/// <summary>court: the table lookup, the separators, the annex order and the list.</summary>
public class CourtTests
{
    [Theory]
    [InlineData("8.26")]
    [InlineData("826")]
    [InlineData("8-26")]
    [InlineData(" 8 26 ")]
    [InlineData("8..26")]
    public void GetFindsACodeWithSeparatorsAtAnyPlace(string value)
    {
        Assert.True(Court.IsValid(value));
        Assert.Equal(
            new CourtInfo("826", "8", "26", "TJSP", "Tribunal de Justiça de São Paulo"),
            Court.Get(value));
    }

    [Theory]
    [InlineData("6.25", "TRE-SE")]
    [InlineData("6.26", "TRE-SP")]
    public void GetFollowsTheAnnexOrderOfTheStates(string value, string acronym) =>
        Assert.Equal(acronym, Court.Get(value)?.Acronym);

    [Theory]
    [InlineData("4.07")]
    [InlineData("6.90")]
    [InlineData("8.28")]
    [InlineData("9.14")]
    [InlineData("8/26")]
    [InlineData("82")]
    [InlineData("8260")]
    [InlineData("\uFF18\uFF12\uFF16")]
    [InlineData("")]
    [InlineData(null)]
    public void GetIsNullForAnythingElse(string? value)
    {
        Assert.False(Court.IsValid(value));
        Assert.Null(Court.Get(value));
    }

    [Fact]
    public void TheCapCountsCodePointsBeforeTheTrim()
    {
        Assert.True(Court.IsValid("826" + new string(' ', 253)));
        Assert.False(Court.IsValid("826" + new string(' ', 254)));
    }

    [Fact]
    public void ListGivesThe107CodesInOrder()
    {
        string[] codes = Court.List().Select(row => row.Code).ToArray();
        Assert.Equal(107, codes.Length);
        Assert.Equal(codes.Order(StringComparer.Ordinal), codes);
    }
}
