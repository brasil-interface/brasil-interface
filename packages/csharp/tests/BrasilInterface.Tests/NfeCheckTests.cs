using Xunit;

namespace BrasilInterface.Tests;

/// <summary>nfeCheck: expectedTotal formula and fixed-order pre-send checks.</summary>
public class NfeCheckTests
{
    private const string ValidKey = "35260747300005000101550010000000011000000013";
    private const string ValidIssuer = "47.300.005/0001-01";
    private const string OtherIssuer = "11.222.333/0001-81";
    private const string ValidCpf = "52998224725";

    [Fact]
    public void ExpectedTotalComputesVnf()
    {
        Assert.Equal(11000L, NfeCheck.ExpectedTotal(10000L, 500L, 200L, 1700L));
        Assert.Equal(0L, NfeCheck.ExpectedTotal(0L, 0L, 0L, 0L));
    }

    [Theory]
    [InlineData(-1, 0, 0, 0)]
    [InlineData(0, -1, 0, 0)]
    [InlineData(0, 0, -1, 0)]
    [InlineData(0, 0, 0, -1)]
    public void ExpectedTotalRejectsNegativeAmountsWithR1(long products, long discount, long icmsDeson, long additions)
    {
        BrasilInterfaceException e = Assert.Throws<BrasilInterfaceException>(() => NfeCheck.ExpectedTotal(products, discount, icmsDeson, additions));
        Assert.Equal(ErrorKind.InvalidInput, e.Kind);
        Assert.Equal("nfeCheck.expectedTotal", e.Function);
        Assert.Equal("nfeCheck.R1", e.Rule);
    }

    private static IReadOnlyList<string> Check(
        string? accessKey,
        string? issuerCnpj,
        string? recipientDocument,
        long productsTotalCents,
        long discountCents,
        long icmsDesonCents,
        long additionsCents,
        long invoiceTotalCents) =>
        NfeCheck.Check(new NfeCheckInput(
            accessKey,
            issuerCnpj,
            recipientDocument,
            productsTotalCents,
            discountCents,
            icmsDesonCents,
            additionsCents,
            invoiceTotalCents));

    private static IReadOnlyList<string> CheckItem(
        string? ncmCode,
        string? cfopCode,
        string? taxSituation,
        string? quantity,
        string? unitPrice,
        long itemTotalCents) =>
        NfeCheck.CheckItem(new NfeCheckItemInput(
            ncmCode,
            cfopCode,
            taxSituation,
            quantity,
            unitPrice,
            itemTotalCents));

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData(null)]
    [InlineData(ValidCpf)]
    [InlineData(OtherIssuer)]
    public void CheckReturnsEmptyForValidFields(string? recipient) =>
        Assert.Empty(Check(ValidKey, ValidIssuer, recipient, 10000, 500, 0, 500, 10000));

    [Fact]
    public void CheckReportsIssuesInFixedOrder() =>
        Assert.Equal(
            ["invalid_access_key", "invalid_issuer_cnpj", "invalid_recipient_document", "total_mismatch"],
            Check("35260747300005000101550010000000011000000014", "47300005000102", "123", 10000, 0, 0, 0, 9999));

    [Fact]
    public void CheckReportsIssuerKeyMismatchOnlyWhenBothValid()
    {
        Assert.Equal(["issuer_key_mismatch"], Check(ValidKey, OtherIssuer, "", 10000, 0, 0, 0, 10000));
        Assert.Equal(["invalid_access_key"], Check("bad", OtherIssuer, "", 10000, 0, 0, 0, 10000));
        Assert.Equal(["invalid_issuer_cnpj"], Check(ValidKey, "bad", "", 10000, 0, 0, 0, 10000));
    }

    [Fact]
    public void CheckReportsNegativeAmountWithoutTotalMismatch()
    {
        Assert.Equal(["negative_amount"], Check(ValidKey, ValidIssuer, "", -100, 0, 0, 0, -100));
        Assert.Equal(["negative_amount"], Check(ValidKey, ValidIssuer, "", 100, 0, 0, 0, -1));
    }

    [Theory]
    [InlineData("000", "2.5", "10.00", 2500)]
    [InlineData("101", "3", "0.3333", 100)]
    [InlineData("000", " 2 ", " 10.00 ", 2000)]
    [InlineData("000", "2", "10.00", 2001)]
    [InlineData("000", "2", "10.00", 1999)]
    public void CheckItemReturnsEmptyForValidCstAndCsosn(string taxSituation, string quantity, string unitPrice, long total) =>
        Assert.Empty(CheckItem("01012100", "5102", taxSituation, quantity, unitPrice, total));

    [Fact]
    public void CheckItemReportsIssuesInFixedOrder()
    {
        Assert.Equal(
            ["invalid_ncm", "invalid_cfop", "invalid_tax_situation", "item_total_mismatch"],
            CheckItem("00000000", "9999", "99", "2", "10.00", 2500));
        Assert.Equal(
            ["item_total_mismatch"],
            CheckItem("01012100", "5102", "000", "2", "10.00", 2002));
    }

    [Theory]
    [InlineData("-1", "10.00", 0)]
    [InlineData("2", "-1.00", 0)]
    [InlineData("2", "10.00", -1)]
    [InlineData("1.12345", "10.00", 0)]
    [InlineData("1", "1.12345678901", 0)]
    [InlineData("100000000000", "1", 0)]
    [InlineData("1,5", "10.00", 0)]
    [InlineData(null, "10.00", 0)]
    public void CheckItemReportsNegativeAmountWithoutTotalMismatch(string? quantity, string? unitPrice, long total) =>
        Assert.Equal(["invalid_amount"], CheckItem("01012100", "5102", "000", quantity, unitPrice, total));

    [Fact]
    public void CheckItemRoundsHalfEvenAndDoesNotOverflow()
    {
        Assert.Empty(CheckItem("01012100", "5102", "000", "1", "0.025", 2));
        Assert.Equal(["item_total_mismatch"], CheckItem("01012100", "5102", "000", "1", "0.025", 4));
        Assert.Empty(CheckItem("01012100", "5102", "000", "1", "0.035", 4));
        Assert.Equal(["item_total_mismatch"], CheckItem("01012100", "5102", "000", "1", "0.035", 2));
        Assert.Equal(["item_total_mismatch"], CheckItem("01012100", "5102", "000", "99999999999", "99999999999", 0));
    }

    [Fact]
    public void AMissingRecordIsABadArgument()
    {
        BrasilInterfaceException check = Assert.Throws<BrasilInterfaceException>(() => NfeCheck.Check(null));
        Assert.Equal((ErrorKind.InvalidArgument, "nfeCheck.check", "fields", "nfeCheck.R3"), (check.Kind, check.Function, check.Field, check.Rule));
        BrasilInterfaceException item = Assert.Throws<BrasilInterfaceException>(() => NfeCheck.CheckItem(null));
        Assert.Equal((ErrorKind.InvalidArgument, "nfeCheck.checkItem", "fields", "nfeCheck.R4"), (item.Kind, item.Function, item.Field, item.Rule));
    }
}
