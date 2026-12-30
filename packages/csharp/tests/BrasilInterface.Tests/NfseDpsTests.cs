using Xunit;

namespace BrasilInterface.Tests;

/// <summary>nfseDps: validation, parsing, building, and error kind/function/rule for nfseDps.R1 to R3.</summary>
public class NfseDpsTests
{
    private const string CnpjId = "DPS355030824730000500010100001000000000000001";
    private const string CnpjAlnumId = "DPS3550308212ABC34501DE3500001000000000000001";
    private const string CpfId = "DPS355030810001234567890900001000000000000001";

    [Theory]
    [InlineData(CnpjId)]
    [InlineData(CnpjAlnumId)]
    [InlineData(CpfId)]
    [InlineData("  dps 3550308 212abc34501de35 00001 000000000000001  ")]
    public void IsValidIdAcceptsValidValues(string value) => Assert.True(NfseDps.IsValidId(value));

    [Theory]
    [InlineData("DPS355030811111234567890900001000000000000001")]
    [InlineData("DPS355030810001234567890A00001000000000000001")]
    [InlineData("DPS355030A24730000500010100001000000000000001")]
    [InlineData("DPS35503082473000050001010000A000000000000001")]
    [InlineData("NFS355030824730000500010100001000000000000001")]
    [InlineData("DPS355030834730000500010100001000000000000001")]
    [InlineData("")]
    [InlineData(null)]
    public void IsValidIdRejectsInvalidValues(string? value) => Assert.False(NfseDps.IsValidId(value));

    [Fact]
    public void IsValidIdRejectsOverLongValues() => Assert.False(NfseDps.IsValidId(new string('1', 257)));

    [Fact]
    public void ParseIdReturnsFieldsAndStripsCpfPrefix()
    {
        Assert.Equal(
            new NfseDpsIdInfo("3550308", "2", "47300005000101", "00001", "000000000000001"),
            NfseDps.ParseId(CnpjId));
        Assert.Equal(
            new NfseDpsIdInfo("3550308", "2", "12ABC34501DE35", "00001", "000000000000001"),
            NfseDps.ParseId("dps3550308212abc34501de3500001000000000000001"));
        Assert.Equal(
            new NfseDpsIdInfo("3550308", "1", "12345678909", "00001", "000000000000001"),
            NfseDps.ParseId(CpfId));
    }

    [Theory]
    [InlineData("bad")]
    [InlineData(null)]
    public void ParseIdRaisesRuleR1(string? value)
    {
        BrasilInterfaceException e = Assert.Throws<BrasilInterfaceException>(() => NfseDps.ParseId(value));
        Assert.Equal(ErrorKind.InvalidInput, e.Kind);
        Assert.Equal("nfseDps.parseId", e.Function);
        Assert.Equal("nfseDps.R1", e.Rule);
    }

    [Fact]
    public void BuildIdTrimsUpperCasesAndZeroPadsFields()
    {
        Assert.Equal(CnpjId, NfseDps.BuildId(Input("3550308", "2", "47300005000101", "1", "1")));
        Assert.Equal(CnpjAlnumId, NfseDps.BuildId(Input("\u00A03550308 ", " 2 ", " 12abc34501de35 ", " 1 ", " 1 ")));
        Assert.Equal(CpfId, NfseDps.BuildId(Input("3550308", "1", "12345678909", "1", "1")));
    }

    [Theory]
    [InlineData("355030", "2", "47300005000101", "1", "1")]
    [InlineData("355030A", "2", "47300005000101", "1", "1")]
    [InlineData("3550308", "3", "47300005000101", "1", "1")]
    [InlineData("3550308", "1", "1234567890A", "1", "1")]
    [InlineData("3550308", "1", "1234567890", "1", "1")]
    [InlineData("3550308", "2", "4730000500010", "1", "1")]
    [InlineData("3550308", "2", "4730000500010{", "1", "1")]
    [InlineData("3550308", "2", "47300005000101", "", "1")]
    [InlineData("3550308", "2", "47300005000101", "A", "1")]
    [InlineData("3550308", "2", "47300005000101", "123456", "1")]
    [InlineData("3550308", "2", "47300005000101", "1", "")]
    [InlineData("3550308", "2", "47300005000101", "1", "A")]
    [InlineData("3550308", "2", "47300005000101", "1", "1234567890123456")]
    [InlineData(null, "2", "47300005000101", "1", "1")]
    [InlineData("3550308", null, "47300005000101", "1", "1")]
    [InlineData("3550308", "2", null, "1", "1")]
    [InlineData("3550308", "2", "47300005000101", null, "1")]
    [InlineData("3550308", "2", "47300005000101", "1", null)]
    public void BuildIdRaisesRuleR3(
        string? municipalityCode,
        string? inscType,
        string? insc,
        string? series,
        string? number)
    {
        AssertBuildRule(Input(municipalityCode, inscType, insc, series, number));
    }

    [Fact]
    public void BuildIdRaisesRuleR3ForNullRecord() => AssertBuildRule(null);

    private static NfseDpsIdInput Input(
        string? municipalityCode,
        string? inscType,
        string? insc,
        string? series,
        string? number) =>
        new()
        {
            MunicipalityCode = municipalityCode!,
            InscType = inscType!,
            Insc = insc!,
            Series = series!,
            Number = number!,
        };

    private static void AssertBuildRule(NfseDpsIdInput? fields)
    {
        BrasilInterfaceException e = Assert.Throws<BrasilInterfaceException>(() => NfseDps.BuildId(fields));
        Assert.Equal(ErrorKind.InvalidInput, e.Kind);
        Assert.Equal("nfseDps.buildId", e.Function);
        Assert.Equal("nfseDps.R3", e.Rule);
    }
}
