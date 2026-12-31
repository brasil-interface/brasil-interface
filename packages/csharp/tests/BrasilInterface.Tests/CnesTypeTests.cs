using Xunit;

namespace BrasilInterface.Tests;

/// <summary>cnesType: 1- or 2-digit lookup with left-zero-padding, null/over-long handling, and ascending list.</summary>
public class CnesTypeTests
{
    [Theory]
    [InlineData("01")]
    [InlineData("02")]
    [InlineData("22")]
    [InlineData("73")]
    [InlineData("85")]
    [InlineData("1")]
    [InlineData("2")]
    [InlineData("4")]
    [InlineData("5")]
    [InlineData("7")]
    [InlineData(" 01 ")]
    [InlineData("\n73\n")]
    [InlineData(" 1 ")]
    public void IsValidAcceptsTheCodesOfTheTable(string value) => Assert.True(CnesType.IsValid(value));

    [Theory]
    [InlineData("00")]
    [InlineData("03")]
    [InlineData("06")]
    [InlineData("99")]
    [InlineData("0")]
    [InlineData("3")]
    [InlineData("6")]
    [InlineData("9")]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("001")]
    [InlineData("0 1")]
    [InlineData("1a")]
    [InlineData("A1")]
    [InlineData("01.")]
    [InlineData("０１")]
    [InlineData("٠١")]
    [InlineData("１")]
    public void IsValidIsFalseForAnyKeyOutsideTheTable(string value) => Assert.False(CnesType.IsValid(value));

    [Fact]
    public void IsValidHandlesNullAndCodePointCap()
    {
        Assert.False(CnesType.IsValid(null));
        Assert.True(CnesType.IsValid("01" + new string(' ', 254)));
        Assert.True(CnesType.IsValid("1" + new string(' ', 255)));
        Assert.False(CnesType.IsValid("01" + new string(' ', 255)));
        Assert.False(CnesType.IsValid("01" + new string(' ', 253) + "😀"));
    }

    [Fact]
    public void GetReturnsTheRecordOfACode()
    {
        Assert.Equal(new CnesTypeInfo("01", "POSTO DE SAUDE"), CnesType.Get("01"));
        Assert.Equal(new CnesTypeInfo("01", "POSTO DE SAUDE"), CnesType.Get("1"));
        Assert.Equal(new CnesTypeInfo("07", "HOSPITAL ESPECIALIZADO"), CnesType.Get("7"));
        Assert.Equal(new CnesTypeInfo("22", "CONSULTORIO ISOLADO"), CnesType.Get("22"));
        Assert.Equal(new CnesTypeInfo("73", "PRONTO ATENDIMENTO"), CnesType.Get(" 73 "));
        Assert.Equal(new CnesTypeInfo("85", "CENTRO DE IMUNIZACAO"), CnesType.Get("85"));
    }

    [Theory]
    [InlineData("00")]
    [InlineData("03")]
    [InlineData("3")]
    [InlineData("0 1")]
    [InlineData("001")]
    [InlineData("1a")]
    [InlineData("０１")]
    [InlineData("")]
    [InlineData(null)]
    public void GetGivesNullForAnUnknownOrMalformedKey(string? value) => Assert.Null(CnesType.Get(value));

    [Fact]
    public void GetGivesNullForAnOverLongValue() => Assert.Null(CnesType.Get(new string('1', 257)));

    [Fact]
    public void ListGivesAllThirtyNineCodesInAscendingOrder()
    {
        IReadOnlyList<CnesTypeInfo> items = CnesType.List();
        Assert.Equal(39, items.Count);
        Assert.False(items is List<CnesTypeInfo>);
        Assert.Equal(new CnesTypeInfo("01", "POSTO DE SAUDE"), items[0]);
        Assert.Equal(new CnesTypeInfo("85", "CENTRO DE IMUNIZACAO"), items[^1]);
        for (int i = 1; i < items.Count; i++)
        {
            Assert.True(string.CompareOrdinal(items[i - 1].Code, items[i].Code) < 0);
        }
    }
}
