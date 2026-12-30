using System.Linq;
using System.Text.Json;
using Xunit;

namespace BrasilInterface.Tests;

/// <summary>pixPayment: the refund body, and the payments, refunds and charges of a notification (R1 to R8).</summary>
public class PixPaymentTests
{
    private const string EndToEnd = "E12345678202009091221abcdef12345";
    private const string Paid = "2020-09-09T20:15:00.358Z";

    private static string Pix(string extra = "") =>
        "{\"endToEndId\":\"" + EndToEnd + "\",\"valor\":\"110.00\",\"horario\":\"" + Paid + "\"" + extra + "}";

    private static BrasilInterfaceException Error(Action call) => Assert.Throws<BrasilInterfaceException>(call);

    [Fact]
    public void ARefundIsJsonThatReadsBack()
    {
        const string description = "Troco \"devolvido\" \\";
        using JsonDocument doc = JsonDocument.Parse(PixPayment.BuildRefund(new RefundInput { Amount = "7.9", Description = description }));
        Assert.Equal("7.90", doc.RootElement.GetProperty("valor").GetString());
        Assert.Equal(description, doc.RootElement.GetProperty("descricao").GetString());
    }

    [Fact]
    public void HalfOfASurrogatePairIsNotText()
    {
        foreach (string description in new[] { "a\uD800", "\uDC00b" })
        {
            BrasilInterfaceException error = Error(() => PixPayment.BuildRefund(new RefundInput { Amount = "1.00", Description = description }));
            Assert.Equal(ErrorKind.InvalidArgument, error.Kind);
            Assert.Equal("pixPayment.R1", error.Rule);
        }

        Assert.Contains("😀", PixPayment.BuildRefund(new RefundInput { Amount = "1.00", Description = "😀" }), StringComparison.Ordinal);
    }

    [Fact]
    public void APaymentAndItsRefundsComeFromTheSameBody()
    {
        string refund = "{\"id\":\"1\",\"rtrId\":\"D12345678202009091221abcdf098765\",\"valor\":\"10.00\",\"horario\":{\"solicitacao\":\"" + Paid + "\"},\"status\":\"EM_PROCESSAMENTO\"}";
        string body = "{\"pix\":[" + Pix() + "," + Pix(",\"devolucoes\":[" + refund + "]") + "]}";
        Assert.Equal(2, PixPayment.GetPayments(body).Count);
        Assert.Equal(
            new PixRefundInfo(EndToEnd, "1", "D12345678202009091221abcdf098765", "10.00", "EM_PROCESSAMENTO", "ORIGINAL", Paid, null, null),
            Assert.Single(PixPayment.GetRefunds(body)));
    }

    [Fact]
    public void TheBodyOfAChargeThatWasBuiltIsNotANotification()
    {
        string body = PixCharge.BuildImmediate(new ImmediateChargeInput { Receiver = "cobranca@example.com", Amount = "1.00" });
        BrasilInterfaceException error = Error(() => PixPayment.GetPayments(body));
        Assert.Equal(ErrorKind.InvalidInput, error.Kind);
        Assert.Equal("pixPayment.R6", error.Rule);
    }

    [Theory]
    [InlineData("1.234", "amount", "pixPayment.R2")]
    [InlineData("0.00", "amount", "pixPayment.R2")]
    [InlineData("-1.00", "amount", "pixPayment.R2")]
    public void AnAmountIsAboveZeroInTheFormOfPixChargeR5(string amount, string field, string rule)
    {
        BrasilInterfaceException error = Error(() => PixPayment.BuildRefund(new RefundInput { Amount = amount }));
        Assert.Equal(ErrorKind.InvalidArgument, error.Kind);
        Assert.Equal(field, error.Field);
        Assert.Equal(rule, error.Rule);
    }

    [Fact]
    public void ARefundNeedsItsFieldsAndItsNatureAndDescriptionAreChecked()
    {
        Assert.Equal("fields", Error(() => PixPayment.BuildRefund(null)).Field);
        Assert.Equal("pixPayment.R1", Error(() => PixPayment.BuildRefund(new RefundInput { Amount = null! })).Rule);
        Assert.Equal("pixPayment.R3", Error(() => PixPayment.BuildRefund(new RefundInput { Amount = "1.00", Nature = "X" })).Rule);
        Assert.Equal("{\"valor\":\"1.00\",\"natureza\":\"RETIRADA\"}", PixPayment.BuildRefund(new RefundInput { Amount = "1.00", Nature = "RETIRADA" }));
        Assert.Equal("pixPayment.R4", Error(() => PixPayment.BuildRefund(new RefundInput { Amount = "1.00", Description = "" })).Rule);
        Assert.Equal("pixPayment.R4", Error(() => PixPayment.BuildRefund(new RefundInput { Amount = "1.00", Description = "a\nb" })).Rule);
        Assert.Equal("pixPayment.R4", Error(() => PixPayment.BuildRefund(new RefundInput { Amount = "1.00", Description = new string('a', 141) })).Rule);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("[]")]
    [InlineData("\"text\"")]
    [InlineData("{\"pix\":[]} {}")]
    [InlineData("{\"pix\":[],}")]
    [InlineData("{\"pix\":[]} // comment")]
    [InlineData("{\"pix\":NaN}")]
    [InlineData("{'pix':[]}")]
    [InlineData("{\"pix\":[]")]
    public void ATextThatIsNotOneJsonObjectIsInvalidInput(string? body)
    {
        BrasilInterfaceException error = Error(() => PixPayment.GetPayments(body));
        Assert.Equal(ErrorKind.InvalidInput, error.Kind);
        Assert.Equal("pixPayment.R5", error.Rule);
    }

    [Fact]
    public void NestingDeeperThanTheReaderAllowsIsInvalidInput()
    {
        string Nested(int depth) => "{\"pix\":[],\"other\":" + new string('[', depth - 1) + new string(']', depth - 1) + "}";
        Assert.Empty(PixPayment.GetPayments(Nested(64)));
        Assert.Equal("pixPayment.R5", Error(() => PixPayment.GetPayments(Nested(65))).Rule);
    }

    [Fact]
    public void ALoneSurrogateIsInvalidInput()
    {
        string raw = "{\"pix\":[" + Pix().Replace(EndToEnd, "E\ud800", StringComparison.Ordinal) + "]}";
        string escaped = "{\"pix\":[" + Pix().Replace(EndToEnd, "E\\ud800", StringComparison.Ordinal) + "]}";
        Assert.Equal("pixPayment.R5", Error(() => PixPayment.GetPayments(raw)).Rule);
        Assert.Equal("pixPayment.R5", Error(() => PixPayment.GetPayments(escaped)).Rule);
    }

    [Fact]
    public void ABodyHasUpToAMillionCodePoints()
    {
        const string start = "{\"pix\":[],\"x\":\"";
        string body = start + string.Concat(Enumerable.Repeat("\U0001F600", 1_000_000 - start.Length - 2)) + "\"}";
        Assert.Empty(PixPayment.GetPayments(body));
        Assert.Equal("pixPayment.R5", Error(() => PixPayment.GetPayments(body + " ")).Rule);
    }

    [Theory]
    [InlineData("{}", "pixPayment.R6")]
    [InlineData("{\"pix\":{}}", "pixPayment.R6")]
    [InlineData("{\"pix\":[1]}", "pixPayment.R5")]
    [InlineData("{\"pix\":[{\"endToEndId\":\"E\",\"valor\":\"1.5\",\"horario\":\"x\"}]}", "pixPayment.R5")]
    [InlineData("{\"pix\":[{\"endToEndId\":\"\",\"valor\":\"1.50\",\"horario\":\"x\"}]}", "pixPayment.R5")]
    [InlineData("{\"pix\":[{\"endToEndId\":1,\"valor\":\"1.50\",\"horario\":\"x\"}]}", "pixPayment.R5")]
    [InlineData("{\"pix\":[{\"endToEndId\":\"E\",\"valor\":\"1.50\",\"horario\":null}]}", "pixPayment.R5")]
    [InlineData("{\"pix\":[{\"endToEndId\":\"E\",\"valor\":\"1.50\",\"horario\":\"x\",\"txid\":\"\"}]}", "pixPayment.R5")]
    [InlineData("{\"pix\":[{\"endToEndId\":\"E\",\"valor\":\"1.50\",\"horario\":\"x\",\"txid\":5}]}", "pixPayment.R5")]
    public void AWrongPaymentIsInvalidInput(string body, string rule)
    {
        Assert.Equal(rule, Error(() => PixPayment.GetPayments(body)).Rule);
    }

    [Fact]
    public void AnOptionalPaymentFieldThatIsNullIsNone()
    {
        string body = "{\"pix\":[" + Pix(",\"txid\":null,\"chave\":\"cobranca@example.com\"") + "]}";
        Assert.Equal(
            new PixPaymentInfo(EndToEnd, "110.00", Paid, null, "cobranca@example.com", null),
            Assert.Single(PixPayment.GetPayments(body)));
    }

    [Theory]
    [InlineData("{\"pix\":[{\"endToEndId\":\"E\",\"valor\":\"1.50\",\"horario\":\"x\",\"devolucoes\":{}}]}", "pixPayment.R5")]
    [InlineData("{\"pix\":[{\"endToEndId\":\"E\",\"valor\":\"1.50\",\"horario\":\"x\",\"devolucoes\":[{\"id\":\"1\",\"rtrId\":\"D\",\"valor\":\"1.00\",\"status\":\"X\"}]}]}", "pixPayment.R5")]
    [InlineData("{\"pix\":[{\"endToEndId\":\"E\",\"valor\":\"1.50\",\"horario\":\"x\",\"devolucoes\":[{\"id\":\"1\",\"rtrId\":\"D\",\"valor\":\"1.00\",\"horario\":{},\"status\":\"X\",\"natureza\":\"\"}]}]}", "pixPayment.R5")]
    [InlineData("{\"pix\":[{\"endToEndId\":\"E\",\"valor\":\"1.50\",\"horario\":\"x\",\"devolucoes\":[5]}]}", "pixPayment.R5")]
    [InlineData("{\"pix\":[{\"endToEndId\":\"E\",\"valor\":\"1.50\",\"horario\":\"x\",\"devolucoes\":[{\"id\":\"1\",\"rtrId\":\"D\",\"valor\":\"1.00\",\"horario\":[],\"status\":\"X\"}]}]}", "pixPayment.R5")]
    public void AWrongRefundIsInvalidInput(string body, string rule)
    {
        Assert.Equal(rule, Error(() => PixPayment.GetRefunds(body)).Rule);
    }

    [Fact]
    public void ARefundWithItsNatureAndReasonIsRead()
    {
        string body = "{\"pix\":[{\"endToEndId\":\"E\",\"valor\":\"1.50\",\"horario\":\"x\",\"devolucoes\":[" +
            "{\"id\":\"1\",\"rtrId\":\"D\",\"valor\":\"1.00\",\"horario\":{\"liquidacao\":\"2020-09-10\"},\"status\":\"NAO_REALIZADO\",\"natureza\":\"RETIRADA\",\"motivo\":\"Recusada\"}]}]}";
        Assert.Equal(
            new PixRefundInfo("E", "1", "D", "1.00", "NAO_REALIZADO", "RETIRADA", null, "2020-09-10", "Recusada"),
            Assert.Single(PixPayment.GetRefunds(body)));
        Assert.Empty(PixPayment.GetRefunds("{\"pix\":[]}"));
        Assert.Equal("pixPayment.R7", Error(() => PixPayment.GetRefunds("{}")).Rule);
    }

    [Theory]
    [InlineData("{}", "pixPayment.R8")]
    [InlineData("{\"cobs\":{}}", "pixPayment.R8")]
    [InlineData("{\"cobs\":[{\"txid\":\"t\",\"status\":\"ATIVA\",\"valor\":{\"original\":\"1\"}}]}", "pixPayment.R5")]
    [InlineData("{\"cobs\":[{\"txid\":\"t\",\"status\":\"ATIVA\",\"valor\":5}]}", "pixPayment.R5")]
    [InlineData("{\"cobs\":[{\"txid\":\"t\",\"status\":\"ATIVA\",\"valor\":{\"original\":\"1.5\"}}]}", "pixPayment.R5")]
    [InlineData("{\"cobsv\":[{\"txid\":\"t\",\"status\":null}]}", "pixPayment.R5")]
    public void AWrongChargeNoticeIsInvalidInput(string body, string rule)
    {
        Assert.Equal(rule, Error(() => PixPayment.GetCharges(body)).Rule);
    }

    [Fact]
    public void ChargeNoticesComeImmediateFirstAndAbsentAmountsAreNone()
    {
        string body = "{\"cobsv\":[{\"txid\":\"t2\",\"status\":\"CONCLUIDA\"}],\"cobs\":[{\"txid\":\"t1\",\"status\":\"ATIVA\",\"valor\":null,\"pixCopiaECola\":\"00020101\"}]}";
        Assert.Equal(
            [
                new PixChargeNotice("immediate", "t1", "ATIVA", null, "00020101"),
                new PixChargeNotice("due", "t2", "CONCLUIDA", null, null),
            ],
            PixPayment.GetCharges(body));
    }
}
