import { BodyReader } from "../pixBody.js";
import { FieldReader, money } from "../pixFields.js";

/** The fields {@link buildRefund} takes, all text. */
export interface RefundInput {
  /** The amount in reais to give back, such as `7.89` (R2). */
  amount: string;
  /** `ORIGINAL` or `RETIRADA` (R3). Without it, the PSP takes `ORIGINAL`. */
  nature?: string | null;
  /** The text shown to the payer, up to 140 characters (R4). */
  description?: string | null;
}

/** A received Pix. */
export interface PixPaymentInfo {
  /** The end-to-end id, unique for each Pix. */
  endToEndId: string;
  /** The amount in reais, such as `110.00`. */
  amount: string;
  /** When it was paid, as the PSP writes it. */
  paidAt: string;
  /** The txid of the charge it pays, if any. */
  txid: string | null;
  /** The Pix key that received. */
  receiver: string | null;
  /** The text the payer wrote. */
  message: string | null;
}

/** A refund of a received Pix. */
export interface PixRefundInfo {
  /** The end-to-end id of the Pix. */
  endToEndId: string;
  /** The id the receiver gave the refund. */
  refundId: string;
  /** The id of the refund in the Pix system (`rtrId`). */
  returnId: string;
  amount: string;
  /** `EM_PROCESSAMENTO`, `DEVOLVIDO`, `NAO_REALIZADO`, or a status the API adds later. */
  status: string;
  nature: string;
  requestedAt: string | null;
  settledAt: string | null;
  /** Why it was refused, if it was. */
  reason: string | null;
}

/** A charge that changed. */
export interface PixChargeNotice {
  /** `immediate` or `due`. */
  type: string;
  txid: string;
  /** `ATIVA`, `CONCLUIDA` and others, as the PSP writes it. */
  status: string;
  amount: string | null;
  /** The Pix code to copy and paste. */
  pixCode: string | null;
}

/**
 * Builds the JSON body that asks for a refund, for `PUT /pix/{e2eid}/devolucao/{id}` of the Pix API (R1). It sends
 * nothing. Throws {@link BrasilInterfaceError} (`invalid_argument`) for the first field that is wrong, or for one the
 * record does not have.
 */
export function buildRefund(fields: RefundInput): string {
  const declared = ["amount", "nature", "description"];
  const read = new FieldReader("pixPayment.buildRefund", "R1", declared, fields);
  let body = `{"valor":${money(read.positive("amount", "R2", read.required("amount")))}`;
  const nature = read.optional("nature");
  if (nature !== undefined) {
    body += `,"natureza":"${read.choice("nature", "R3", ["ORIGINAL", "RETIRADA"], nature)}"`;
  }
  const description = read.optional("description");
  if (description !== undefined) {
    body += `,"descricao":${read.text("description", "R4", 140, description)}`;
  }
  return `${body}}`;
}

/**
 * The payments of a notification, in order (R6). A notification does not prove the payment: confirm the sender or ask
 * the PSP. Throws {@link BrasilInterfaceError} (`invalid_input`) for a body that is not the JSON of a Pix notification.
 */
export function getPayments(body: string): PixPaymentInfo[] {
  const read = new BodyReader("pixPayment.getPayments", "R5");
  const items = read.list(read.parse(body), "pix", "R6");
  if (items === undefined) {
    throw read.bad("pix", "R6");
  }
  return items.map((pix) => ({
    endToEndId: read.text(pix, "endToEndId"),
    amount: read.amount(pix, "valor"),
    paidAt: read.text(pix, "horario"),
    txid: read.optional(pix, "txid"),
    receiver: read.optional(pix, "chave"),
    message: read.optional(pix, "infoPagador"),
  }));
}

/** The refunds of every payment of a notification, in order (R7). The errors are those of {@link getPayments}. */
export function getRefunds(body: string): PixRefundInfo[] {
  const read = new BodyReader("pixPayment.getRefunds", "R5");
  const items = read.list(read.parse(body), "pix", "R7");
  if (items === undefined) {
    throw read.bad("pix", "R7");
  }
  return items.flatMap((pix) => {
    const endToEndId = read.text(pix, "endToEndId");
    return (read.list(pix, "devolucoes") ?? []).map((refund) => {
      const times = read.object(refund["horario"], "horario");
      return {
        endToEndId,
        refundId: read.text(refund, "id"),
        returnId: read.text(refund, "rtrId"),
        amount: read.amount(refund, "valor"),
        status: read.text(refund, "status"),
        nature: read.optional(refund, "natureza") ?? "ORIGINAL",
        requestedAt: read.optional(times, "solicitacao"),
        settledAt: read.optional(times, "liquidacao"),
        reason: read.optional(refund, "motivo"),
      };
    });
  });
}

/** The charges of a charge notification: the immediate ones, then the ones with a due date (R8). */
export function getCharges(body: string): PixChargeNotice[] {
  const read = new BodyReader("pixPayment.getCharges", "R5");
  const node = read.parse(body);
  const immediate = read.list(node, "cobs", "R8");
  const due = read.list(node, "cobsv", "R8");
  if (immediate === undefined && due === undefined) {
    throw read.bad("cobs", "R8");
  }
  return Object.entries({ immediate, due }).flatMap(([type, charges = []]) =>
    charges.map((charge) => ({
      type,
      txid: read.text(charge, "txid"),
      status: read.text(charge, "status"),
      amount: read.optionalAmount(read.child(charge, "valor"), "original"),
      pixCode: read.optional(charge, "pixCopiaECola"),
    })),
  );
}
