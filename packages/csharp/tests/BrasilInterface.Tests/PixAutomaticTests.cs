using System.Text.Json;
using Xunit;

namespace BrasilInterface.Tests;

/// <summary>pixAutomatic: the recurrence id, and the bodies of recurrences, confirmations, charges and notices (R1 to R16).</summary>
public class PixAutomaticTests
{
    private const string Id = "RR1234567820240115abcdefghijk";

    private static RecurrenceInput Recurrence() => new()
    {
        Contract = "63100862",
        PayerTaxId = "123.456.789-09",
        PayerName = "Fulano de Tal",
        StartDate = "2024-04-01",
        Frequency = "MENSAL",
        RetryPolicy = "NAO_PERMITE",
    };

    private static RecurringChargeInput Charge() => new()
    {
        RecurrenceId = Id,
        Amount = "106.07",
        DueDate = "2024-04-15",
        Account = "012682",
        AccountType = "CORRENTE",
    };

    private static ConfirmationInput Confirmation() => new()
    {
        RecurrenceId = "RN123456782024011577825445612",
        ExpiresAt = "2023-12-20T12:17:11.926Z",
        PayerTaxId = "12345678909",
        Ispb = "91193552",
        Account = "550689",
    };

    private static BrasilInterfaceException Error(Action call) => Assert.Throws<BrasilInterfaceException>(call);

    [Fact]
    public void ARecurrenceIsJsonThatReadsBack()
    {
        using JsonDocument doc = JsonDocument.Parse(PixAutomatic.BuildRecurrence(Recurrence() with { MinimumAmount = "50" }));
        JsonElement root = doc.RootElement;
        Assert.Equal("63100862", root.GetProperty("vinculo").GetProperty("contrato").GetString());
        Assert.Equal("12345678909", root.GetProperty("vinculo").GetProperty("devedor").GetProperty("cpf").GetString());
        Assert.Equal("2024-04-01", root.GetProperty("calendario").GetProperty("dataInicial").GetString());
        Assert.Equal("MENSAL", root.GetProperty("calendario").GetProperty("periodicidade").GetString());
        Assert.Equal("50.00", root.GetProperty("valor").GetProperty("valorMinimoRecebedor").GetString());
        Assert.Equal("NAO_PERMITE", root.GetProperty("politicaRetentativa").GetString());
    }

    [Fact]
    public void TheIdOfARecurrenceIsTrimmedInACharge()
    {
        using JsonDocument doc = JsonDocument.Parse(PixAutomatic.BuildCharge(Charge() with { RecurrenceId = " " + Id + " " }));
        Assert.Equal(Id, doc.RootElement.GetProperty("idRec").GetString());
        Assert.True(doc.RootElement.GetProperty("ajusteDiaUtil").GetBoolean());
        Assert.Equal("2024-01-15", PixAutomatic.GetRecurrenceInfo(" " + Id + " ").CreatedOn);
    }

    [Fact]
    public void ARejectionSaysWhy()
    {
        string body = "{\"recs\":[{\"idRec\":\"" + Id + "\",\"status\":\"REJEITADA\",\"encerramento\":{\"rejeicao\":{\"codigo\":\"AP13\",\"descricao\":\"Rejeitada pelo pagador\"}}}]}";
        Assert.Equal(
            [new RecurrenceNotice(Id, "REJEITADA", "AP13", "Rejeitada pelo pagador")],
            PixAutomatic.GetRecurrences(body));
    }

    [Theory]
    [InlineData("RR1234567820240115abcdefghijk", true)]
    [InlineData("  RR1234567820240115abcdefghijk\t", true)]
    [InlineData("RN1234567820240115abcdefghijk", true)]
    [InlineData("RX1234567820240115abcdefghijk", false)]
    [InlineData("RR1234567820240115abcdefghij", false)]
    [InlineData("RR1234567820240115abcdefghijkk", false)]
    [InlineData("RR1234567a20240115abcdefghijk", false)]
    [InlineData("RR1234567820240230abcdefghijk", false)]
    [InlineData("RR1234567820241315abcdefghijk", false)]
    [InlineData("RR1234567820240115abcdefghijk\n", true)]
    [InlineData("RR1234567820240115abcdefghijk\n\n", true)]
    [InlineData("rR1234567820240115abcdefghijk", false)]
    [InlineData("", false)]
    public void AnIdIsValidWhenItHasTheForm(string value, bool valid)
    {
        Assert.Equal(valid, PixAutomatic.IsValidRecurrenceId(value));
    }

    [Fact]
    public void TheIdPredicateNeverThrowsAndNullIsNotValid()
    {
        Assert.False(PixAutomatic.IsValidRecurrenceId(null));
    }

    [Fact]
    public void AnIdSaysWhetherItAllowsRetryAndWhoAndWhen()
    {
        Assert.Equal(new RecurrenceIdInfo(false, "12345678", "2024-01-15"), PixAutomatic.GetRecurrenceInfo("RN1234567820240115abcdefghijk"));
        Assert.Equal(ErrorKind.InvalidInput, Error(() => PixAutomatic.GetRecurrenceInfo(null)).Kind);
        Assert.Equal("pixAutomatic.R1", Error(() => PixAutomatic.GetRecurrenceInfo("x")).Rule);
    }

    [Theory]
    [InlineData("contract")]
    [InlineData("payerTaxId")]
    [InlineData("payerName")]
    [InlineData("startDate")]
    [InlineData("frequency")]
    [InlineData("retryPolicy")]
    public void AMissingRequiredFieldIsInvalidArgument(string field)
    {
        RecurrenceInput input = Recurrence();
        RecurrenceInput missing = field switch
        {
            "contract" => input with { Contract = null! },
            "payerTaxId" => input with { PayerTaxId = null! },
            "payerName" => input with { PayerName = null! },
            "startDate" => input with { StartDate = null! },
            "frequency" => input with { Frequency = null! },
            _ => input with { RetryPolicy = null! },
        };
        BrasilInterfaceException error = Error(() => PixAutomatic.BuildRecurrence(missing));
        Assert.Equal(ErrorKind.InvalidArgument, error.Kind);
        Assert.Equal(field, error.Field);
        Assert.Equal("pixAutomatic.R3", error.Rule);
    }

    [Fact]
    public void ARecurrenceFieldsAreCheckedInTheirOrder()
    {
        Assert.Equal("fields", Error(() => PixAutomatic.BuildRecurrence(null)).Field);
        Assert.Equal("pixAutomatic.R4", Error(() => PixAutomatic.BuildRecurrence(Recurrence() with { Contract = new string('1', 36) })).Rule);
        Assert.Equal("pixAutomatic.R4", Error(() => PixAutomatic.BuildRecurrence(Recurrence() with { PayerTaxId = "1" })).Rule);
        Assert.Equal("pixAutomatic.R4", Error(() => PixAutomatic.BuildRecurrence(Recurrence() with { PayerName = "" })).Rule);
        Assert.Equal("pixAutomatic.R6", Error(() => PixAutomatic.BuildRecurrence(Recurrence() with { StartDate = "2024-02-30" })).Rule);
        Assert.Equal("pixAutomatic.R5", Error(() => PixAutomatic.BuildRecurrence(Recurrence() with { Frequency = "DIARIO" })).Rule);
        Assert.Equal("pixAutomatic.R5", Error(() => PixAutomatic.BuildRecurrence(Recurrence() with { RetryPolicy = "SIM" })).Rule);
        Assert.Equal("pixAutomatic.R6", Error(() => PixAutomatic.BuildRecurrence(Recurrence() with { EndDate = "2024-03-31" })).Rule);
        Assert.Equal("pixAutomatic.R6", Error(() => PixAutomatic.BuildRecurrence(Recurrence() with { EndDate = "2024-13-01" })).Rule);
        Assert.Equal("pixAutomatic.R4", Error(() => PixAutomatic.BuildRecurrence(Recurrence() with { Description = new string('d', 36) })).Rule);
    }

    [Fact]
    public void AnAmountOfARecurrenceIsFixedOrTheLowestMaximumNotBoth()
    {
        Assert.Contains("\"valor\":{\"valorRec\":\"35.00\"}", PixAutomatic.BuildRecurrence(Recurrence() with { Amount = "35" }), StringComparison.Ordinal);
        Assert.DoesNotContain("\"valor\"", PixAutomatic.BuildRecurrence(Recurrence()), StringComparison.Ordinal);
        Assert.Equal("pixAutomatic.R7", Error(() => PixAutomatic.BuildRecurrence(Recurrence() with { Amount = "0" })).Rule);
        Assert.Equal("pixAutomatic.R7", Error(() => PixAutomatic.BuildRecurrence(Recurrence() with { MinimumAmount = "0" })).Rule);
        BrasilInterfaceException both = Error(() => PixAutomatic.BuildRecurrence(Recurrence() with { Amount = "1", MinimumAmount = "2" }));
        Assert.Equal("minimumAmount", both.Field);
        Assert.Equal("pixAutomatic.R7", both.Rule);
    }

    [Theory]
    [InlineData("0108", "\"loc\":108")]
    [InlineData("9007199254740991", "\"loc\":9007199254740991")]
    [InlineData("9007199254740992", null)]
    [InlineData("9999999999999999", null)]
    [InlineData("12a", null)]
    [InlineData("", null)]
    public void ALocationIsNumberedToTheSafeIntegers(string location, string? json)
    {
        RecurrenceInput input = Recurrence() with { Location = location };
        if (json is null)
        {
            Assert.Equal("pixAutomatic.R8", Error(() => PixAutomatic.BuildRecurrence(input)).Rule);
        }
        else
        {
            Assert.Contains(json, PixAutomatic.BuildRecurrence(input), StringComparison.Ordinal);
        }
    }

    [Theory]
    [InlineData("33beb661beda44a8928fef47dbeb2dc5", true)]
    [InlineData(" 33beb661beda44a8928fef47dbeb2dc5", false)]
    [InlineData("33beb661beda44a8928fef47dbeb2dc5!", false)]
    public void ATxidOfARecurrenceIsTheCharge(string txid, bool valid)
    {
        RecurrenceInput input = Recurrence() with { Txid = txid };
        if (valid)
        {
            Assert.Contains("\"ativacao\":{\"dadosJornada\":{\"txid\":\"" + txid + "\"}}", PixAutomatic.BuildRecurrence(input), StringComparison.Ordinal);
        }
        else
        {
            Assert.Equal("pixAutomatic.R8", Error(() => PixAutomatic.BuildRecurrence(input)).Rule);
        }
    }

    [Fact]
    public void AConfirmationIsJsonAndItsFieldsAreChecked()
    {
        using JsonDocument doc = JsonDocument.Parse(PixAutomatic.BuildConfirmation(Confirmation() with { Branch = "2569" }));
        JsonElement destinatario = doc.RootElement.GetProperty("destinatario");
        Assert.Equal("2569", destinatario.GetProperty("agencia").GetString());
        Assert.Equal("91193552", destinatario.GetProperty("ispbParticipante").GetString());
        Assert.Equal("2023-12-20T12:17:11.926Z", doc.RootElement.GetProperty("calendario").GetProperty("dataExpiracaoSolicitacao").GetString());

        Assert.Equal("fields", Error(() => PixAutomatic.BuildConfirmation(null)).Field);
        Assert.Equal("pixAutomatic.R9", Error(() => PixAutomatic.BuildConfirmation(Confirmation() with { RecurrenceId = "x" })).Rule);
        Assert.Equal("pixAutomatic.R10", Error(() => PixAutomatic.BuildConfirmation(Confirmation() with { ExpiresAt = "2023-12-20 12:17:11" })).Rule);
        Assert.Equal("pixAutomatic.R10", Error(() => PixAutomatic.BuildConfirmation(Confirmation() with { ExpiresAt = "2023-02-30T12:00:00Z" })).Rule);
        Assert.Equal("pixAutomatic.R10", Error(() => PixAutomatic.BuildConfirmation(Confirmation() with { ExpiresAt = "2023-12-20T12:17:11Z\n" })).Rule);
        Assert.Equal("pixAutomatic.R11", Error(() => PixAutomatic.BuildConfirmation(Confirmation() with { PayerTaxId = "1" })).Rule);
        Assert.Equal("pixAutomatic.R11", Error(() => PixAutomatic.BuildConfirmation(Confirmation() with { Ispb = "9119355" })).Rule);
        Assert.Equal("pixAutomatic.R11", Error(() => PixAutomatic.BuildConfirmation(Confirmation() with { Account = new string('1', 21) })).Rule);
        Assert.Equal("pixAutomatic.R11", Error(() => PixAutomatic.BuildConfirmation(Confirmation() with { Branch = "12345" })).Rule);
    }

    [Fact]
    public void AChargeIsJsonAndItsFieldsAreChecked()
    {
        using JsonDocument doc = JsonDocument.Parse(PixAutomatic.BuildCharge(Charge() with
        {
            Branch = "9708",
            AdjustToBusinessDay = "false",
            Message = "Serviços de Streamming",
        }));
        JsonElement root = doc.RootElement;
        Assert.False(root.GetProperty("ajusteDiaUtil").GetBoolean());
        Assert.Equal("Serviços de Streamming", root.GetProperty("infoAdicional").GetString());
        Assert.Equal("9708", root.GetProperty("recebedor").GetProperty("agencia").GetString());
        Assert.Equal("CORRENTE", root.GetProperty("recebedor").GetProperty("tipoConta").GetString());

        Assert.Equal("fields", Error(() => PixAutomatic.BuildCharge(null)).Field);
        Assert.Equal("pixAutomatic.R7", Error(() => PixAutomatic.BuildCharge(Charge() with { Amount = "1.234" })).Rule);
        Assert.Equal("pixAutomatic.R6", Error(() => PixAutomatic.BuildCharge(Charge() with { DueDate = "2024-04-31" })).Rule);
        Assert.Equal("pixAutomatic.R11", Error(() => PixAutomatic.BuildCharge(Charge() with { Account = "" })).Rule);
        Assert.Equal("pixAutomatic.R12", Error(() => PixAutomatic.BuildCharge(Charge() with { AccountType = "CONTA" })).Rule);
        Assert.Equal("pixAutomatic.R11", Error(() => PixAutomatic.BuildCharge(Charge() with { Branch = "" })).Rule);
        Assert.Equal("pixAutomatic.R13", Error(() => PixAutomatic.BuildCharge(Charge() with { AdjustToBusinessDay = "TRUE" })).Rule);
        Assert.Equal("pixAutomatic.R4", Error(() => PixAutomatic.BuildCharge(Charge() with { Message = "a\u0007b" })).Rule);
        Assert.Equal("pixAutomatic.R4", Error(() => PixAutomatic.BuildCharge(Charge() with { Message = new string('m', 141) })).Rule);
    }

    [Fact]
    public void ANoticeReadsTheReasonFromTheCancellationWhenThereIsNoRejection()
    {
        string body = "{\"recs\":[" +
            "{\"idRec\":\"" + Id + "\",\"status\":\"CANCELADA\",\"encerramento\":{\"cancelamento\":{\"codigo\":\"AP1\",\"descricao\":\"Pelo recebedor\"}}}," +
            "{\"idRec\":\"" + Id + "\",\"status\":\"CANCELADA\",\"encerramento\":{\"rejeicao\":{},\"cancelamento\":{\"descricao\":\"Vazia\"}}}," +
            "{\"idRec\":\"" + Id + "\",\"status\":\"APROVADA\"}," +
            "{\"idRec\":\"" + Id + "\",\"status\":\"APROVADA\",\"encerramento\":null}]}";
        Assert.Equal(
            [
                new RecurrenceNotice(Id, "CANCELADA", "AP1", "Pelo recebedor"),
                new RecurrenceNotice(Id, "CANCELADA", null, "Vazia"),
                new RecurrenceNotice(Id, "APROVADA", null, null),
                new RecurrenceNotice(Id, "APROVADA", null, null),
            ],
            PixAutomatic.GetRecurrences(body));
    }

    [Theory]
    [InlineData("{}", "pixAutomatic.R15")]
    [InlineData("{\"recs\":{}}", "pixAutomatic.R15")]
    [InlineData("{\"recs\":[5]}", "pixAutomatic.R14")]
    [InlineData("{\"recs\":[{\"status\":\"X\"}]}", "pixAutomatic.R14")]
    [InlineData("{\"recs\":[{\"idRec\":\"x\",\"status\":\"X\",\"encerramento\":5}]}", "pixAutomatic.R14")]
    [InlineData("{\"recs\":[{\"idRec\":\"x\",\"status\":\"X\",\"encerramento\":{\"rejeicao\":[]}}]}", "pixAutomatic.R14")]
    [InlineData("{\"recs\":[{\"idRec\":\"x\",\"status\":\"X\",\"encerramento\":{\"cancelamento\":{\"codigo\":\"\"}}}]}", "pixAutomatic.R14")]
    public void AWrongRecurrenceNoticeIsInvalidInput(string body, string rule)
    {
        Assert.Equal(rule, Error(() => PixAutomatic.GetRecurrences(body)).Rule);
    }

    [Fact]
    public void ARecurringChargeNoticeReadsItsAmountAndItsReason()
    {
        string body = "{\"cobsr\":[{\"idRec\":\"" + Id + "\",\"txid\":\"3136957d93134f2184b369e8f1c0729d\",\"status\":\"ATIVA\",\"valor\":{\"original\":\"100.00\"}}," +
            "{\"idRec\":\"" + Id + "\",\"txid\":\"3136957d93134f2184b369e8f1c0729e\",\"status\":\"REJEITADA\",\"encerramento\":{\"rejeicao\":{\"codigo\":\"AP2\"}}}]}";
        Assert.Equal(
            [
                new RecurringChargeNotice(Id, "3136957d93134f2184b369e8f1c0729d", "ATIVA", "100.00", null, null),
                new RecurringChargeNotice(Id, "3136957d93134f2184b369e8f1c0729e", "REJEITADA", null, "AP2", null),
            ],
            PixAutomatic.GetCharges(body));
        Assert.Equal("pixAutomatic.R16", Error(() => PixAutomatic.GetCharges("{}")).Rule);
        Assert.Equal("pixAutomatic.R14", Error(() => PixAutomatic.GetCharges("{\"cobsr\":[{\"idRec\":\"" + Id + "\",\"status\":\"ATIVA\",\"txid\":\"t\",\"valor\":{\"original\":\"1.234\"}}]}")).Rule);
        Assert.Equal("pixAutomatic.R14", Error(() => PixAutomatic.GetCharges("{\"cobsr\":[{\"idRec\":\"" + Id + "\",\"status\":\"ATIVA\"}]}")).Rule);
    }

    [Theory]
    [InlineData("")]
    [InlineData("[]")]
    [InlineData("{\"recs\":[],\"cobsr\":[],}")]
    public void ANoticeThatIsNotAnObjectIsInvalidInput(string body)
    {
        BrasilInterfaceException error = Error(() => PixAutomatic.GetRecurrences(body));
        Assert.Equal(ErrorKind.InvalidInput, error.Kind);
        Assert.Equal("pixAutomatic.R14", error.Rule);
    }
}
