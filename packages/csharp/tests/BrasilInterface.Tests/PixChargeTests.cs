using System.Text.Json;
using Xunit;

namespace BrasilInterface.Tests;

/// <summary>pixCharge: the JSON body of an immediate and a due charge, the txid rule and the last payment day (R1 to R19).</summary>
public class PixChargeTests
{
    private static DueChargeInput Charge() => new()
    {
        Receiver = "cobranca@example.com",
        Amount = "37.00",
        DueDate = "2026-07-31",
        PayerTaxId = "11222333000181",
        PayerName = "Empresa de Alimentos SA",
    };

    [Fact]
    public void AnImmediateChargeIsJsonThatReadsBack()
    {
        const string payerName = "Ana \"Naná\" \\ Souza";
        using JsonDocument doc = JsonDocument.Parse(PixCharge.BuildImmediate(new ImmediateChargeInput
        {
            Receiver = "cobranca@example.com",
            Amount = "37.00",
            PayerTaxId = "11222333000181",
            PayerName = payerName,
        }));
        JsonElement root = doc.RootElement;
        Assert.Equal(86_400, root.GetProperty("calendario").GetProperty("expiracao").GetInt32());
        Assert.Equal("11222333000181", root.GetProperty("devedor").GetProperty("cnpj").GetString());
        Assert.Equal(payerName, root.GetProperty("devedor").GetProperty("nome").GetString());
        Assert.Equal("37.00", root.GetProperty("valor").GetProperty("original").GetString());
        Assert.Equal("cobranca@example.com", root.GetProperty("chave").GetString());
    }

    [Fact]
    public void ADueChargeWithFineAndDiscountIsJsonThatReadsBack()
    {
        using JsonDocument doc = JsonDocument.Parse(PixCharge.BuildDue(Charge() with
        {
            FineType = "2",
            FineValue = "2",
            InterestType = "3",
            InterestValue = "1",
            DiscountType = "1",
            DiscountValue = "5.5",
            DiscountDate = "2026-07-20",
        }));
        JsonElement valor = doc.RootElement.GetProperty("valor");
        Assert.Equal("37.00", valor.GetProperty("original").GetString());
        Assert.Equal(2, valor.GetProperty("multa").GetProperty("modalidade").GetInt32());
        Assert.Equal("2.00", valor.GetProperty("multa").GetProperty("valorPerc").GetString());
        Assert.Equal(3, valor.GetProperty("juros").GetProperty("modalidade").GetInt32());
        Assert.Equal("1.00", valor.GetProperty("juros").GetProperty("valorPerc").GetString());
        JsonElement desconto = valor.GetProperty("desconto");
        Assert.Equal(1, desconto.GetProperty("modalidade").GetInt32());
        JsonElement fixedDate = desconto.GetProperty("descontoDataFixa")[0];
        Assert.Equal("2026-07-20", fixedDate.GetProperty("data").GetString());
        Assert.Equal("5.50", fixedDate.GetProperty("valorPerc").GetString());
    }

    [Fact]
    public void AnErrorNamesTheFieldAndTheRule()
    {
        BrasilInterfaceException error = Assert.Throws<BrasilInterfaceException>(
            () => PixCharge.BuildDue(Charge() with { DiscountDate = "2026-07-20" }));
        Assert.Equal(ErrorKind.InvalidArgument, error.Kind);
        Assert.Equal("pixCharge.buildDue", error.Function);
        Assert.Equal("discountDate", error.Field);
        Assert.Equal("pixCharge.R15", error.Rule);
    }

    [Fact]
    public void TheClosedDaysAreNotChanged()
    {
        string[] closed = ["2026-08-03", "2026-07-31"];
        string[] before = [.. closed];
        Assert.Equal("2026-08-04", PixCharge.GetLastPaymentDate("2026-07-31", 0, closed));
        Assert.Equal(before, closed);
    }

    [Fact]
    public void ANullTxidIsNotValid()
    {
        Assert.False(PixCharge.IsValidTxid(null));
    }

    [Fact]
    public void NullOptionsAreTheDefaults()
    {
        Assert.Equal("2026-07-31", PixCharge.GetLastPaymentDate("2026-07-31", 0, [], null));
    }

    [Fact]
    public void ValidityDaysAreZeroOrMore()
    {
        BrasilInterfaceException error = Assert.Throws<BrasilInterfaceException>(() => PixCharge.GetLastPaymentDate("2026-07-31", -1, []));
        Assert.Equal(ErrorKind.InvalidArgument, error.Kind);
        Assert.Equal("validityDays", error.Field);
        Assert.Equal("pixCharge.R18", error.Rule);
    }

    [Fact]
    public void ClosedDaysMustBeAListOfDays()
    {
        BrasilInterfaceException missing = Assert.Throws<BrasilInterfaceException>(() => PixCharge.GetLastPaymentDate("2026-07-31", 0, null));
        Assert.Equal("closedDays", missing.Field);
        Assert.Equal("pixCharge.R17", missing.Rule);
        BrasilInterfaceException notDay = Assert.Throws<BrasilInterfaceException>(() => PixCharge.GetLastPaymentDate("2026-07-31", 0, ["2026-02-30"]));
        Assert.Equal(ErrorKind.InvalidArgument, notDay.Kind);
        Assert.Equal("pixCharge.R17", notDay.Rule);
    }

    [Fact]
    public void ALastDayPastTheCalendarIsOutOfRange()
    {
        BrasilInterfaceException huge = Assert.Throws<BrasilInterfaceException>(() => PixCharge.GetLastPaymentDate("2026-07-31", 1_000_000_000_000_000, []));
        Assert.Equal(ErrorKind.OutOfRange, huge.Kind);
        Assert.Equal("pixCharge.R19", huge.Rule);
        // The day after 9999-12-30 is 9999-12-31, closed here, so the count walks past the last day.
        BrasilInterfaceException end = Assert.Throws<BrasilInterfaceException>(() => PixCharge.GetLastPaymentDate("9999-12-30", 1, ["9999-12-31"]));
        Assert.Equal(ErrorKind.OutOfRange, end.Kind);
        Assert.Equal("pixCharge.R19", end.Rule);
    }
}
