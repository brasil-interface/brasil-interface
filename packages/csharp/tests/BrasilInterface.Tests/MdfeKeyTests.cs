using Xunit;

namespace BrasilInterface.Tests;

/// <summary>mdfeKey: the layout, the model, the check digit, the fields and build, and the kind, function and rule of each raise.</summary>
public class MdfeKeyTests
{
    private const string Valid = "35260747300005000101580010000000011000000014";
    private const string Cte = "35260747300005000101570010000000011000000010";
    private const string Nfe = "35260747300005000101550010000000011000000013";

    private static readonly MdfeKeyInput Fields = new()
    {
        Uf = "35",
        YearMonth = "2026-07",
        Issuer = "47300005000101",
        Series = "1",
        Number = "1",
        EmissionType = "1",
        NumericCode = "00000001",
    };

    private static BrasilInterfaceException Thrown(Action action) => Assert.Throws<BrasilInterfaceException>(action);

    /// <summary>The valid key with one character replaced.</summary>
    private static string With(int index, string c) => Valid[..index] + c + Valid[(index + 1)..];

    /// <summary>The fields with one of them replaced by the value (null is a missing field).</summary>
    private static MdfeKeyInput Set(string field, string? value) => field switch
    {
        "uf" => Fields with { Uf = value! },
        "yearMonth" => Fields with { YearMonth = value! },
        "issuer" => Fields with { Issuer = value! },
        "series" => Fields with { Series = value! },
        "number" => Fields with { Number = value! },
        "emissionType" => Fields with { EmissionType = value! },
        _ => Fields with { NumericCode = value! },
    };

    [Theory]
    [InlineData(Valid)]
    [InlineData("3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014")]
    [InlineData("  35260712abc34501de35580010000000011100000009  ")]
    [InlineData("35260700017286809725589200000000011100000002")] // a CPF in the issuer positions
    public void IsValidAcceptsSpacesCaseLettersAndACpfIssuer(string value) => Assert.True(MdfeKey.IsValid(value));

    [Fact]
    public void IsValidIsFalseForAWrongDigitAnotherModelOrAnOverLongValue()
    {
        Assert.False(MdfeKey.IsValid(With(43, "5")));
        Assert.False(MdfeKey.IsValid(Cte));
        Assert.False(MdfeKey.IsValid(new string('1', 300)));
        Assert.False(MdfeKey.IsValid(null));
    }

    [Fact]
    public void FormatGroupsFourAndParseReturnsTheCanonicalForm()
    {
        Assert.Equal("3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014", MdfeKey.Format(Valid));
        Assert.Equal(Valid, MdfeKey.Parse(" 3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014 "));
        Assert.Equal(With(43, "5"), MdfeKey.Parse(With(43, "5"))); // parse does not check the check digit
    }

    [Fact]
    public void GetInfoReturnsTheFieldsOfTheKey()
    {
        Assert.Equal(
            new MdfeKeyInfo("35", "2026-07", "47300005000101", "58", "001", "000000001", "1", "00000001", "4"),
            MdfeKey.GetInfo(Valid));
        Assert.Equal(
            new MdfeKeyInfo("35", "2026-07", "12ABC34501DE35", "58", "001", "000000001", "1", "10000000", "9"),
            MdfeKey.GetInfo("35260712abc34501de35580010000000011100000009"));
    }

    [Fact]
    public void GetInfoRaisesInvalidCheckDigitForAWrongDigit()
    {
        BrasilInterfaceException e = Thrown(() => MdfeKey.GetInfo(With(43, "5")));
        Assert.Equal(ErrorKind.InvalidCheckDigit, e.Kind);
        Assert.Equal("mdfeKey.getInfo", e.Function);
        Assert.Equal("mdfeKey.R6", e.Rule);
        Assert.Null(e.Field);
    }

    [Theory]
    [InlineData("", "mdfeKey.R1")]
    [InlineData("   ", "mdfeKey.R1")]
    [InlineData("A", "mdfeKey.R1")] // one letter: the length is wrong
    [InlineData("3526074730000500010158001000000001100000001", "mdfeKey.R1")] // 43 characters
    [InlineData("3-", "mdfeKey.R2")] // a symbol outranks the length
    [InlineData("3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014 4", "mdfeKey.R1")] // 45 after the spaces go
    [InlineData("35260747300005000101560010000000011000000014", "mdfeKey.R5")] // model 56
    public void RawValuesNameTheRuleTheValueBreaks(string value, string rule) => AssertBreaks(value, rule);

    [Theory]
    [InlineData(0, "A", "mdfeKey.R4")] // a letter at position 1
    [InlineData(0, "a", "mdfeKey.R4")] // a lower-case letter at position 1, folded first
    [InlineData(0, "\u0660", "mdfeKey.R2")] // an Arabic-Indic digit is not ASCII
    [InlineData(6, "\u00E9", "mdfeKey.R2")] // an accented letter inside the issuer
    [InlineData(30, "A", "mdfeKey.R4")] // a letter in a digit-only run, after the issuer
    [InlineData(20, "-", "mdfeKey.R2")] // a symbol
    [InlineData(20, "\t", "mdfeKey.R2")] // a tab is not a separator
    public void AStrayCharacterNamesItsRule(int index, string c, string rule) => AssertBreaks(With(index, c), rule);

    [Fact]
    public void NullAndOverLongValuesAreInvalidInputWithTheLengthRule()
    {
        Assert.Equal("mdfeKey.R1", Thrown(() => MdfeKey.Format(null)).Rule);
        Assert.Equal("mdfeKey.R1", Thrown(() => MdfeKey.Parse(null)).Rule);
        Assert.Equal("mdfeKey.R1", Thrown(() => MdfeKey.GetInfo(null)).Rule);
        Assert.Equal("mdfeKey.R1", Thrown(() => MdfeKey.Parse(new string('1', 300))).Rule);
    }

    [Fact]
    public void AnNfeKeyIsNotAnMdfeKey()
    {
        Assert.False(MdfeKey.IsValid(Nfe));
        Assert.Equal("mdfeKey.R5", Thrown(() => MdfeKey.Parse(Nfe)).Rule);
    }

    [Fact]
    public void BuildPadsTheFieldsAndComputesTheDigit()
    {
        Assert.Equal(Valid, MdfeKey.Build(Fields));
        Assert.Equal(
            "35260700017286809725589200000000011100000002",
            MdfeKey.Build(Fields with { Issuer = "172.868.097-25", Series = "920", NumericCode = "10000000" }));
    }

    [Theory]
    [InlineData("47.300.005/0001-01", "47300005000101")]
    [InlineData("12.abc.345/01de-35", "12ABC34501DE35")]
    [InlineData("172.868.097-25", "00017286809725")]
    [InlineData("00017286809725", "00017286809725")]
    public void BuildTakesTheCnpjOrTheCpf(string issuer, string expected) =>
        Assert.Equal(expected, MdfeKey.GetInfo(MdfeKey.Build(Fields with { Issuer = issuer, EmissionType = "3" })).Issuer);

    [Theory]
    [InlineData("172.868.097-25", "1")]
    [InlineData("172.868.097-25", "919")]
    [InlineData("172.868.097-25", "970")]
    [InlineData("47300005000101", "920")]
    [InlineData("47300005000101", "969")]
    public void BuildRefusesASeriesThatDoesNotFitTheIssuer(string issuer, string series)
    {
        BrasilInterfaceException e = Thrown(() => MdfeKey.Build(Fields with { Issuer = issuer, Series = series }));
        Assert.Equal("mdfeKey.R18", e.Rule);
        Assert.Equal("series", e.Field);
    }

    [Theory]
    [InlineData("uf", "20", "R12")]
    [InlineData("yearMonth", "2011-12", "R13")]
    [InlineData("yearMonth", "2026-13", "R13")]
    [InlineData("issuer", "00000000000000", "R14")]
    [InlineData("issuer", "00117286809725", "R14")]
    [InlineData("series", "1000", "R15")]
    [InlineData("number", "0", "R15")]
    [InlineData("emissionType", "4", "R16")]
    [InlineData("emissionType", "", "R16")]
    [InlineData("numericCode", "1", "R17")]
    public void BuildRefusesTheWrongFieldByItsRuleAndName(string field, string value, string rule)
    {
        BrasilInterfaceException e = Thrown(() => MdfeKey.Build(Set(field, value)));
        Assert.Equal(ErrorKind.InvalidArgument, e.Kind);
        Assert.Equal("mdfeKey.build", e.Function);
        Assert.Equal($"mdfeKey.{rule}", e.Rule);
        Assert.Equal(field, e.Field);
    }

    [Theory]
    [InlineData("uf")]
    [InlineData("series")]
    [InlineData("numericCode")]
    public void BuildRefusesAMissingFieldWithR11(string field)
    {
        BrasilInterfaceException e = Thrown(() => MdfeKey.Build(Set(field, null)));
        Assert.Equal("mdfeKey.R11", e.Rule);
        Assert.Equal(field, e.Field);
    }

    [Fact]
    public void BuildRefusesANullRecordWithR11()
    {
        BrasilInterfaceException e = Thrown(() => MdfeKey.Build(null));
        Assert.Equal("mdfeKey.R11", e.Rule);
        Assert.Equal("fields", e.Field);
    }

    [Fact]
    public void BuildRefusesTheFirstWrongFieldFirst()
    {
        BrasilInterfaceException e = Thrown(() => MdfeKey.Build(Fields with { Number = "0", NumericCode = "x" }));
        Assert.Equal("mdfeKey.R15", e.Rule);
        Assert.Equal("number", e.Field);
    }

    /// <summary>Format, Parse and GetInfo each raise invalid_input naming the rule; IsValid is false.</summary>
    private static void AssertBreaks(string value, string rule)
    {
        Assert.False(MdfeKey.IsValid(value));
        Assert.Equal(rule, Thrown(() => MdfeKey.Format(value)).Rule);
        BrasilInterfaceException e = Thrown(() => MdfeKey.Parse(value));
        Assert.Equal(ErrorKind.InvalidInput, e.Kind);
        Assert.Equal("mdfeKey.parse", e.Function);
        Assert.Equal(rule, e.Rule);
        Assert.Equal(rule, Thrown(() => MdfeKey.GetInfo(value)).Rule);
    }
}
