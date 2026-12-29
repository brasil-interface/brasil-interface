using Xunit;

namespace BrasilInterface.Tests;

/// <summary>cteKey: the layout, the model, the check digit, the fields and build, and the kind, function and rule of each raise.</summary>
public class CteKeyTests
{
    private const string Valid = "35260747300005000101570010000000011000000010";
    private const string Mdfe = "35260747300005000101580010000000011000000014";
    private const string Nfe = "35260747300005000101550010000000011000000013";

    private static readonly CteKeyInput Fields = new()
    {
        Uf = "35",
        YearMonth = "2026-07",
        Issuer = "47300005000101",
        Model = "57",
        Series = "1",
        Number = "1",
        EmissionType = "1",
        NumericCode = "00000001",
    };

    private static BrasilInterfaceException Thrown(Action action) => Assert.Throws<BrasilInterfaceException>(action);

    /// <summary>The valid key with one character replaced.</summary>
    private static string With(int index, string c) => Valid[..index] + c + Valid[(index + 1)..];

    /// <summary>The fields with one of them replaced by the value (null is a missing field).</summary>
    private static CteKeyInput Set(string field, string? value) => field switch
    {
        "uf" => Fields with { Uf = value! },
        "yearMonth" => Fields with { YearMonth = value! },
        "issuer" => Fields with { Issuer = value! },
        "model" => Fields with { Model = value! },
        "series" => Fields with { Series = value! },
        "number" => Fields with { Number = value! },
        "emissionType" => Fields with { EmissionType = value! },
        _ => Fields with { NumericCode = value! },
    };

    [Theory]
    [InlineData(Valid)]
    [InlineData("3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010")]
    [InlineData("  35260712abc34501de35570010000000011100000005  ")]
    [InlineData("35260700017286809725579200000000011100000009")] // a CPF in the issuer positions
    public void IsValidAcceptsSpacesCaseLettersAndACpfIssuer(string value) => Assert.True(CteKey.IsValid(value));

    [Fact]
    public void IsValidIsFalseForAWrongDigitAnotherModelOrAnOverLongValue()
    {
        Assert.False(CteKey.IsValid(With(43, "9")));
        Assert.False(CteKey.IsValid(Mdfe));
        Assert.False(CteKey.IsValid(new string('1', 300)));
        Assert.False(CteKey.IsValid(null));
    }

    [Fact]
    public void FormatGroupsFourAndParseReturnsTheCanonicalForm()
    {
        Assert.Equal("3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010", CteKey.Format(Valid));
        Assert.Equal(Valid, CteKey.Parse(" 3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010 "));
        Assert.Equal(With(43, "9"), CteKey.Parse(With(43, "9"))); // parse does not check the check digit
    }

    [Fact]
    public void GetInfoReturnsTheFieldsOfTheKey()
    {
        Assert.Equal(
            new CteKeyInfo("35", "2026-07", "47300005000101", "57", "001", "000000001", "1", "00000001", "0"),
            CteKey.GetInfo(Valid));
        Assert.Equal(
            new CteKeyInfo("35", "2026-07", "12ABC34501DE35", "57", "001", "000000001", "1", "10000000", "5"),
            CteKey.GetInfo("35260712abc34501de35570010000000011100000005"));
    }

    [Fact]
    public void GetInfoRaisesInvalidCheckDigitForAWrongDigit()
    {
        BrasilInterfaceException e = Thrown(() => CteKey.GetInfo(With(43, "9")));
        Assert.Equal(ErrorKind.InvalidCheckDigit, e.Kind);
        Assert.Equal("cteKey.getInfo", e.Function);
        Assert.Equal("cteKey.R6", e.Rule);
        Assert.Null(e.Field);
    }

    [Theory]
    [InlineData("", "cteKey.R1")]
    [InlineData("   ", "cteKey.R1")]
    [InlineData("A", "cteKey.R1")] // one letter: the length is wrong
    [InlineData("3526074730000500010157001000000001100000001", "cteKey.R1")] // 43 characters
    [InlineData("3-", "cteKey.R2")] // a symbol outranks the length
    [InlineData("3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010 0", "cteKey.R1")] // 45 after the spaces go
    [InlineData("35260747300005000101560010000000011000000010", "cteKey.R5")] // model 56
    public void RawValuesNameTheRuleTheValueBreaks(string value, string rule) => AssertBreaks(value, rule);

    [Theory]
    [InlineData(0, "A", "cteKey.R4")] // a letter at position 1
    [InlineData(0, "a", "cteKey.R4")] // a lower-case letter at position 1, folded first
    [InlineData(0, "\u0660", "cteKey.R2")] // an Arabic-Indic digit is not ASCII
    [InlineData(6, "\u00E9", "cteKey.R2")] // an accented letter inside the issuer
    [InlineData(30, "A", "cteKey.R4")] // a letter in a digit-only run, after the issuer
    [InlineData(20, "-", "cteKey.R2")] // a symbol
    [InlineData(20, "\t", "cteKey.R2")] // a tab is not a separator
    public void AStrayCharacterNamesItsRule(int index, string c, string rule) => AssertBreaks(With(index, c), rule);

    [Fact]
    public void NullAndOverLongValuesAreInvalidInputWithTheLengthRule()
    {
        Assert.Equal("cteKey.R1", Thrown(() => CteKey.Format(null)).Rule);
        Assert.Equal("cteKey.R1", Thrown(() => CteKey.Parse(null)).Rule);
        Assert.Equal("cteKey.R1", Thrown(() => CteKey.GetInfo(null)).Rule);
        Assert.Equal("cteKey.R1", Thrown(() => CteKey.Parse(new string('1', 300))).Rule);
    }

    [Fact]
    public void AnNfeKeyIsNotACteKey()
    {
        Assert.False(CteKey.IsValid(Nfe));
        Assert.Equal("cteKey.R5", Thrown(() => CteKey.Parse(Nfe)).Rule);
    }

    [Fact]
    public void BuildPadsTheFieldsAndComputesTheDigit()
    {
        Assert.Equal(Valid, CteKey.Build(Fields));
        Assert.Equal(
            "35260700017286809725579200000000011100000009",
            CteKey.Build(Fields with { Issuer = "172.868.097-25", Series = "920", NumericCode = "10000000" }));
    }

    [Theory]
    [InlineData("47.300.005/0001-01", "47300005000101")]
    [InlineData("12.abc.345/01de-35", "12ABC34501DE35")]
    [InlineData("172.868.097-25", "00017286809725")]
    [InlineData("00017286809725", "00017286809725")]
    public void BuildTakesTheCnpjOrTheCpf(string issuer, string expected) =>
        Assert.Equal(expected, CteKey.GetInfo(CteKey.Build(Set("issuer", issuer))).Issuer);

    [Theory]
    [InlineData("uf", "20", "R12")]
    [InlineData("yearMonth", "2008-12", "R13")]
    [InlineData("yearMonth", "2026-13", "R13")]
    [InlineData("issuer", "00000000000000", "R14")]
    [InlineData("issuer", "00117286809725", "R14")]
    [InlineData("model", "55", "R5")]
    [InlineData("model", "toString", "R5")]
    [InlineData("series", "1000", "R15")]
    [InlineData("number", "000", "R15")]
    [InlineData("emissionType", "2", "R16")]
    [InlineData("emissionType", "", "R16")]
    [InlineData("emissionType", "13", "R16")]
    [InlineData("numericCode", "1", "R17")]
    public void BuildRefusesTheWrongFieldByItsRuleAndName(string field, string value, string rule)
    {
        BrasilInterfaceException e = Thrown(() => CteKey.Build(Set(field, value)));
        Assert.Equal(ErrorKind.InvalidArgument, e.Kind);
        Assert.Equal("cteKey.build", e.Function);
        Assert.Equal($"cteKey.{rule}", e.Rule);
        Assert.Equal(field, e.Field);
    }

    [Theory]
    [InlineData("uf")]
    [InlineData("number")]
    [InlineData("numericCode")]
    public void BuildRefusesAMissingFieldWithR11(string field)
    {
        BrasilInterfaceException e = Thrown(() => CteKey.Build(Set(field, null)));
        Assert.Equal("cteKey.R11", e.Rule);
        Assert.Equal(field, e.Field);
    }

    [Fact]
    public void BuildRefusesANullRecordWithR11()
    {
        BrasilInterfaceException e = Thrown(() => CteKey.Build(null));
        Assert.Equal("cteKey.R11", e.Rule);
        Assert.Equal("fields", e.Field);
    }

    [Fact]
    public void BuildRefusesTheFirstWrongFieldFirst()
    {
        BrasilInterfaceException e = Thrown(() => CteKey.Build(Fields with { Series = "0000", NumericCode = "x" }));
        Assert.Equal("cteKey.R15", e.Rule);
        Assert.Equal("series", e.Field);
    }

    /// <summary>Format, Parse and GetInfo each raise invalid_input naming the rule; IsValid is false.</summary>
    private static void AssertBreaks(string value, string rule)
    {
        Assert.False(CteKey.IsValid(value));
        Assert.Equal(rule, Thrown(() => CteKey.Format(value)).Rule);
        BrasilInterfaceException e = Thrown(() => CteKey.Parse(value));
        Assert.Equal(ErrorKind.InvalidInput, e.Kind);
        Assert.Equal("cteKey.parse", e.Function);
        Assert.Equal(rule, e.Rule);
        Assert.Equal(rule, Thrown(() => CteKey.GetInfo(value)).Rule);
    }
}
