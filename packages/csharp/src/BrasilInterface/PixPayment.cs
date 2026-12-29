using System.Linq;
using System.Text.Json;

namespace BrasilInterface;

/// <summary>The fields <see cref="PixPayment.BuildRefund(RefundInput?)"/> takes, all text.</summary>
public sealed record RefundInput
{
    /// <summary>The amount in reais to give back, such as "7.89" (pixPayment.R2).</summary>
    public required string Amount { get; init; }

    /// <summary>"ORIGINAL" or "RETIRADA" (pixPayment.R3). Without it, the PSP takes "ORIGINAL".</summary>
    public string? Nature { get; init; }

    /// <summary>The text shown to the payer, up to 140 characters (pixPayment.R4).</summary>
    public string? Description { get; init; }
}

/// <summary>A received Pix.</summary>
/// <param name="EndToEndId">The end-to-end id, unique for each Pix.</param>
/// <param name="Amount">The amount in reais, such as "110.00".</param>
/// <param name="PaidAt">When it was paid, as the PSP writes it.</param>
/// <param name="Txid">The txid of the charge it pays, if any.</param>
/// <param name="Receiver">The Pix key that received.</param>
/// <param name="Message">The text the payer wrote.</param>
public sealed record PixPaymentInfo(string EndToEndId, string Amount, string PaidAt, string? Txid, string? Receiver, string? Message);

/// <summary>A refund of a received Pix.</summary>
/// <param name="EndToEndId">The end-to-end id of the Pix.</param>
/// <param name="RefundId">The id the receiver gave the refund.</param>
/// <param name="ReturnId">The id of the refund in the Pix system (rtrId).</param>
/// <param name="Amount">The amount in reais.</param>
/// <param name="Status">"EM_PROCESSAMENTO", "DEVOLVIDO", "NAO_REALIZADO", or a status the API adds later.</param>
/// <param name="Nature">"ORIGINAL" or "RETIRADA".</param>
/// <param name="RequestedAt">When it was requested, if the PSP says.</param>
/// <param name="SettledAt">When it was settled, if it was.</param>
/// <param name="Reason">Why it was refused, if it was.</param>
public sealed record PixRefundInfo(string EndToEndId, string RefundId, string ReturnId, string Amount, string Status, string Nature, string? RequestedAt, string? SettledAt, string? Reason);

/// <summary>A charge that changed.</summary>
/// <param name="Type">"immediate" or "due".</param>
/// <param name="Txid">The txid of the charge.</param>
/// <param name="Status">"ATIVA", "CONCLUIDA" and others, as the PSP writes it.</param>
/// <param name="Amount">The amount in reais, if the notice has it.</param>
/// <param name="PixCode">The Pix code to copy and paste, if the notice has it.</param>
public sealed record PixChargeNotice(string Type, string Txid, string Status, string? Amount, string? PixCode);

/// <summary>Received Pix: the body that asks for a refund, and the bodies the PSP sends to a webhook (pixPayment.R1 to R8).</summary>
public static class PixPayment
{
    /// <summary>
    /// Builds the JSON body that asks for a refund, for <c>PUT /pix/{e2eid}/devolucao/{id}</c> of the Pix API (R1). It sends
    /// nothing. Throws <see cref="BrasilInterfaceException"/> (invalid_argument) for the first field that is wrong, or for a null record.
    /// </summary>
    public static string BuildRefund(RefundInput? fields)
    {
        const string fn = "pixPayment.buildRefund";
        var r = new PixFields.FieldReader(fn, "R1");
        if (fields is null)
        {
            throw r.Bad("fields", "R1");
        }

        string body = "{\"valor\":" + PixFields.Money(r.Positive("amount", "R2", r.Required("amount", fields.Amount)));
        if (fields.Nature is { } nature)
        {
            body += ",\"natureza\":\"" + r.Choice("nature", "R3", ["ORIGINAL", "RETIRADA"], nature) + "\"";
        }

        if (fields.Description is { } description)
        {
            body += ",\"descricao\":" + r.Text("description", "R4", 140, description);
        }

        return body + "}";
    }

    /// <summary>
    /// The payments of a notification, in order (R6). A notification does not prove the payment: confirm the sender or ask
    /// the PSP. Throws <see cref="BrasilInterfaceException"/> (invalid_input) for a body that is not the JSON of a Pix notification.
    /// </summary>
    public static IReadOnlyList<PixPaymentInfo> GetPayments(string? body)
    {
        const string fn = "pixPayment.getPayments";
        var read = new PixBody(fn, "R5");
        using JsonDocument doc = read.Parse(body);
        List<JsonElement> items = read.Items(doc.RootElement, "pix", "R6") ?? throw read.Bad("pix", "R6");
        return items.Select(pix => new PixPaymentInfo(
            read.Required(pix, "endToEndId"),
            read.Amount(pix, "valor"),
            read.Required(pix, "horario"),
            read.Optional(pix, "txid"),
            read.Optional(pix, "chave"),
            read.Optional(pix, "infoPagador"))).ToList();
    }

    /// <summary>The refunds of every payment of a notification, in order (R7). The errors are those of <see cref="GetPayments(string?)"/>.</summary>
    public static IReadOnlyList<PixRefundInfo> GetRefunds(string? body)
    {
        const string fn = "pixPayment.getRefunds";
        var read = new PixBody(fn, "R5");
        using JsonDocument doc = read.Parse(body);
        List<JsonElement> items = read.Items(doc.RootElement, "pix", "R7") ?? throw read.Bad("pix", "R7");
        var refunds = new List<PixRefundInfo>();
        foreach (JsonElement pix in items)
        {
            string endToEndId = read.Required(pix, "endToEndId");
            foreach (JsonElement refund in read.Items(pix, "devolucoes") ?? [])
            {
                JsonElement times = read.Child(refund, "horario") ?? throw read.Bad("horario");
                refunds.Add(new PixRefundInfo(
                    endToEndId,
                    read.Required(refund, "id"),
                    read.Required(refund, "rtrId"),
                    read.Amount(refund, "valor"),
                    read.Required(refund, "status"),
                    read.Optional(refund, "natureza") ?? "ORIGINAL",
                    read.Optional(times, "solicitacao"),
                    read.Optional(times, "liquidacao"),
                    read.Optional(refund, "motivo")));
            }
        }

        return refunds;
    }

    /// <summary>The charges of a charge notification: the immediate ones, then the ones with a due date (R8). The errors are those of <see cref="GetPayments(string?)"/>.</summary>
    public static IReadOnlyList<PixChargeNotice> GetCharges(string? body)
    {
        const string fn = "pixPayment.getCharges";
        var read = new PixBody(fn, "R5");
        using JsonDocument doc = read.Parse(body);
        List<JsonElement>? immediate = read.Items(doc.RootElement, "cobs", "R8");
        List<JsonElement>? due = read.Items(doc.RootElement, "cobsv", "R8");
        if (immediate is null && due is null)
        {
            throw read.Bad("cobs", "R8");
        }

        return Notices("immediate", immediate).Concat(Notices("due", due)).ToList();

        IEnumerable<PixChargeNotice> Notices(string type, List<JsonElement>? charges) => (charges ?? []).Select(charge => new PixChargeNotice(
            type,
            read.Required(charge, "txid"),
            read.Required(charge, "status"),
            read.OptionalAmount(read.Child(charge, "valor"), "original"),
            read.Optional(charge, "pixCopiaECola")));
    }
}
