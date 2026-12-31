using Xunit;

namespace BrasilInterface.Tests;

/// <summary>Every wrong field of a Pix charge names itself and its rule (pixCharge.R2 to R15, C-ERR-3).</summary>
public class PixChargeFieldTests
{
    private static readonly ImmediateChargeInput Immediate = new()
    {
        Receiver = "cobranca@example.com",
        Amount = "37.00",
        PayerTaxId = "11222333000181",
        PayerName = "Empresa",
    };

    private static readonly DueChargeInput Due = new()
    {
        Receiver = "cobranca@example.com",
        Amount = "37.00",
        DueDate = "2026-07-31",
        PayerTaxId = "11222333000181",
        PayerName = "Empresa",
    };

    private static void BadImmediate(string field, string rule, ImmediateChargeInput? fields) =>
        Refused.Argument("pixCharge.buildImmediate", field, rule, () => PixCharge.BuildImmediate(fields));

    private static void BadDue(string field, string rule, DueChargeInput? fields) =>
        Refused.Argument("pixCharge.buildDue", field, rule, () => PixCharge.BuildDue(fields));

    [Fact]
    public void AWrongFieldOfAnImmediateChargeNamesItself()
    {
        BadImmediate("fields", "pixCharge.R3", null);
        BadImmediate("receiver", "pixCharge.R3", Immediate with { Receiver = null! });
        BadImmediate("receiver", "pixCharge.R4", Immediate with { Receiver = "nobody" });
        BadImmediate("amount", "pixCharge.R3", Immediate with { Amount = null! });
        BadImmediate("amount", "pixCharge.R5", Immediate with { Amount = "0.00" });
        BadImmediate("payerTaxId", "pixCharge.R6", Immediate with { PayerTaxId = "11222333000180" });
        BadImmediate("payerName", "pixCharge.R7", Immediate with { PayerName = null });
        BadImmediate("payerName", "pixCharge.R7", Immediate with { PayerTaxId = null });
        BadImmediate("payerName", "pixCharge.R7", Immediate with { PayerName = new string('a', 201) });
        BadImmediate("payerName", "pixCharge.R2", Immediate with { PayerName = "a\nb" });
        BadImmediate("expiration", "pixCharge.R8", Immediate with { Expiration = "1h" });
        BadImmediate("expiration", "pixCharge.R8", Immediate with { Expiration = "0" });
        BadImmediate("expiration", "pixCharge.R8", Immediate with { Expiration = "2147483648" });
        BadImmediate("message", "pixCharge.R9", Immediate with { Message = "" });
        BadImmediate("message", "pixCharge.R2", Immediate with { Message = "a\u0085" });
    }

    [Fact]
    public void AWrongFieldOfADueChargeNamesItself()
    {
        BadDue("fields", "pixCharge.R3", null);
        BadDue("receiver", "pixCharge.R4", Due with { Receiver = "nobody" });
        BadDue("amount", "pixCharge.R3", Due with { Amount = null! });
        BadDue("amount", "pixCharge.R5", Due with { Amount = "1.234" });
        BadDue("dueDate", "pixCharge.R3", Due with { DueDate = null! });
        BadDue("dueDate", "pixCharge.R10", Due with { DueDate = "2026-02-30" });
        BadDue("payerTaxId", "pixCharge.R3", Due with { PayerTaxId = null! });
        BadDue("payerTaxId", "pixCharge.R6", Due with { PayerTaxId = "1" });
        BadDue("payerName", "pixCharge.R3", Due with { PayerName = null! });
        BadDue("validityDays", "pixCharge.R11", Due with { ValidityDays = "10000" });
    }

    [Fact]
    public void AWrongFineInterestRebateOrDiscountNamesItself()
    {
        BadDue("fineType", "pixCharge.R12", Due with { FineType = "3", FineValue = "1" });
        BadDue("fineValue", "pixCharge.R12", Due with { FineType = "1" });
        BadDue("fineValue", "pixCharge.R12", Due with { FineType = "1", FineValue = "0" });
        BadDue("interestType", "pixCharge.R13", Due with { InterestType = "9", InterestValue = "1" });
        BadDue("interestValue", "pixCharge.R13", Due with { InterestValue = "1" });
        BadDue("rebateType", "pixCharge.R14", Due with { RebateType = "3", RebateValue = "1" });
        BadDue("rebateValue", "pixCharge.R14", Due with { RebateType = "1", RebateValue = "37.00" });
        BadDue("discountType", "pixCharge.R15", Due with { DiscountType = "7", DiscountValue = "1" });
        BadDue("discountValue", "pixCharge.R15", Due with { DiscountType = "5", DiscountValue = "100" });
        BadDue("discountDate", "pixCharge.R15", Due with { DiscountType = "1", DiscountValue = "1", DiscountDate = "2026-08-01" });
    }
}
