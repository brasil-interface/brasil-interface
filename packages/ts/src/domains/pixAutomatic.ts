import { BrasilInterfaceError } from "../errors.js";
import { pixAutomaticChoices } from "../generated/data.js";
import { parseDay } from "../isoDate.js";
import { bounded, trimmed } from "../normalise.js";
import { BodyReader, type Node } from "../pixBody.js";
import { FieldReader, money } from "../pixFields.js";
import { isValidTxid } from "./pixCharge.js";

/** What a recurrence id says. */
export interface RecurrenceIdInfo {
  /** Whether a charge can be tried again after its due date. */
  allowsRetry: boolean;
  /** The ISPB of the institution that created it. */
  ispb: string;
  /** The day it was created, `YYYY-MM-DD`. */
  createdOn: string;
}

/** The fields {@link buildRecurrence} takes, all text. */
export interface RecurrenceInput {
  /** The number of the contract, up to 35 characters (R4). */
  contract: string;
  /** The CPF or CNPJ of the payer, masked or not (R4). */
  payerTaxId: string;
  /** The name of the payer, up to 140 characters (R4). */
  payerName: string;
  /** The first day, `YYYY-MM-DD` (R6). */
  startDate: string;
  /** `SEMANAL`, `MENSAL`, `TRIMESTRAL`, `SEMESTRAL` or `ANUAL` (R5). */
  frequency: string;
  /** `NAO_PERMITE` or `PERMITE_3R_7D` (R5). */
  retryPolicy: string;
  /** The last day (R6). Without it, there is no end. */
  endDate?: string | null;
  /** What is charged, up to 35 characters (R4). */
  description?: string | null;
  /** The fixed amount in reais (R7). */
  amount?: string | null;
  /** When the amount varies, the lowest maximum the payer can set (R7). */
  minimumAmount?: string | null;
  /** The number of the location, to show a QR code (R8). */
  location?: string | null;
  /** The txid of the charge that is paid when the payer authorises (R8). */
  txid?: string | null;
}

/** The fields {@link buildConfirmation} takes, all text. */
export interface ConfirmationInput {
  /** The recurrence id (R9). */
  recurrenceId: string;
  /** When the request expires, such as `2026-01-31T23:59:59-03:00` (R10). */
  expiresAt: string;
  /** The CPF or CNPJ of the payer, masked or not (R11). */
  payerTaxId: string;
  /** The ISPB of the PSP of the payer (R11). */
  ispb: string;
  /** The account of the payer (R11). */
  account: string;
  /** The branch of the payer (R11). */
  branch?: string | null;
}

/** The fields {@link buildCharge} takes, all text. */
export interface RecurringChargeInput {
  /** The recurrence id (R9). */
  recurrenceId: string;
  /** The amount in reais (R7). */
  amount: string;
  /** The due date, `YYYY-MM-DD` (R6). */
  dueDate: string;
  /** The account that receives (R11). */
  account: string;
  /** `CORRENTE`, `POUPANCA` or `PAGAMENTO` (R12). */
  accountType: string;
  /** The branch that receives (R11). */
  branch?: string | null;
  /** `true` or `false`: move the due date to a business day (R13). Without it, `true`. */
  adjustToBusinessDay?: string | null;
  /** The text shown to the payer, up to 140 characters (R4). */
  message?: string | null;
}

/** A recurrence that changed. */
export interface RecurrenceNotice {
  recurrenceId: string;
  /** `CRIADA`, `APROVADA`, `REJEITADA`, `EXPIRADA`, `CANCELADA`, or a status the API adds later. */
  status: string;
  /** The code of the rejection or cancellation, if any. */
  reasonCode: string | null;
  reason: string | null;
}

/** A recurring charge that changed. */
export interface RecurringChargeNotice extends RecurrenceNotice {
  txid: string;
  amount: string | null;
}

const ID = /^R([RN])([0-9A-Z]{8})([0-9]{4})([0-9]{2})([0-9]{2})[0-9A-Za-z]{11}$/u;
const TIME =
  /^([0-9]{4}-[0-9]{2}-[0-9]{2})T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]+)?(?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])$/u;
const ISPB = /^[0-9A-Z]{8}$/u;
const LOCATION = /^[0-9]{1,16}$/u;

const RECURRENCE = [
  ...["contract", "payerTaxId", "payerName", "startDate", "frequency", "retryPolicy"],
  ...["endDate", "description", "amount", "minimumAmount", "location", "txid"],
];
const CONFIRMATION = ["recurrenceId", "expiresAt", "payerTaxId", "ispb", "account", "branch"];
const CHARGE = [
  ...["recurrenceId", "amount", "dueDate", "account", "accountType"],
  ...["branch", "adjustToBusinessDay", "message"],
];

/** Reads the fields of a request in the order of its type, and throws at the first wrong one. */
class Reader extends FieldReader {
  constructor(fn: string, declared: readonly string[], fields: unknown) {
    super(fn, "R3", declared, fields);
  }

  /** A day that exists. */
  day(name: string, text: string): string {
    if (parseDay(text) === undefined) {
      throw this.bad(name, "R6");
    }
    return text;
  }

  id(): string {
    const id = trimmed(this.required("recurrenceId")) as string;
    if (!isValidRecurrenceId(id)) {
      throw this.bad("recurrenceId", "R9");
    }
    return `"idRec":"${id}"`;
  }

  account(): string {
    return `"conta":${this.text("account", "R11", 20, this.required("account"))}`;
  }

  /** The `valor` object of a recurrence, after a comma, or nothing. */
  value(): string {
    const fixed = this.optional("amount");
    const amount = fixed === undefined ? undefined : this.positive("amount", "R7", fixed);
    const floor = this.optional("minimumAmount");
    if (floor === undefined) {
      return amount === undefined ? "" : `,"valor":{"valorRec":${money(amount)}}`;
    }
    const minimum = this.positive("minimumAmount", "R7", floor);
    if (amount !== undefined) {
      throw this.bad("minimumAmount", "R7");
    }
    return `,"valor":{"valorMinimoRecebedor":${money(minimum)}}`;
  }
}

/** Whether the value is a well-formed recurrence id, `idRec` (R1). Never throws because of the value. */
export function isValidRecurrenceId(value: string): boolean {
  const [id, , , year, month, day] = ID.exec(bounded(value) ?? "") ?? [];
  return id !== undefined && parseDay(`${year}-${month}-${day}`) !== undefined;
}

/**
 * What a recurrence id says: whether it allows a retry, the ISPB and the creation date (R2).
 * Throws {@link BrasilInterfaceError} (`invalid_input`) for an id that {@link isValidRecurrenceId} refuses.
 */
export function getRecurrenceInfo(value: string): RecurrenceIdInfo {
  if (!isValidRecurrenceId(value)) {
    const fn = "pixAutomatic.getRecurrenceInfo";
    throw new BrasilInterfaceError("invalid_input", fn, `${fn}: not a recurrence id`, {
      rule: "pixAutomatic.R1",
    });
  }
  const id = trimmed(value) as string;
  return {
    allowsRetry: id[1] === "R",
    ispb: id.slice(2, 10),
    createdOn: `${id.slice(10, 14)}-${id.slice(14, 16)}-${id.slice(16, 18)}`,
  };
}

/**
 * Builds the JSON body that creates a recurrence, for `POST /rec` of the Pix API (R3). It sends nothing.
 * Throws {@link BrasilInterfaceError} (`invalid_argument`) for the first field that is wrong, or for one the record
 * does not have.
 */
export function buildRecurrence(fields: RecurrenceInput): string {
  const read = new Reader("pixAutomatic.buildRecurrence", RECURRENCE, fields);
  const contract = read.text("contract", "R4", 35, read.required("contract"));
  const document = read.document(read.required("payerTaxId"), "R4");
  const name = read.text("payerName", "R4", 140, read.required("payerName"));
  const start = read.day("startDate", read.required("startDate"));
  const frequency = read.choice(
    "frequency",
    "R5",
    pixAutomaticChoices.frequency,
    read.required("frequency"),
  );
  const policy = read.choice(
    "retryPolicy",
    "R5",
    pixAutomaticChoices.retryPolicy,
    read.required("retryPolicy"),
  );
  let end = read.optional("endDate");
  if (end !== undefined) {
    if (read.day("endDate", end) < start) {
      throw read.bad("endDate", "R6");
    }
    end = `"dataFinal":"${end}",`;
  }
  const about = read.optional("description");
  const object =
    about === undefined ? "" : `,"objeto":${read.text("description", "R4", 35, about)}`;
  const value = read.value();
  const location = read.optional("location");
  if (
    location !== undefined &&
    !(LOCATION.test(location) && Number.isSafeInteger(Number(location)))
  ) {
    throw read.bad("location", "R8");
  }
  const loc = location === undefined ? "" : `,"loc":${Number(location)}`;
  const txid = read.optional("txid");
  if (txid !== undefined && !(isValidTxid(txid) && trimmed(txid) === txid)) {
    throw read.bad("txid", "R8");
  }
  const journey = txid === undefined ? "" : `,"ativacao":{"dadosJornada":{"txid":"${txid}"}}`;
  const link = `"vinculo":{"contrato":${contract},"devedor":{${document},"nome":${name}}${object}}`;
  const calendar = `"calendario":{"dataInicial":"${start}",${end ?? ""}"periodicidade":"${frequency}"}`;
  return `{${link},${calendar}${value},"politicaRetentativa":"${policy}"${loc}${journey}}`;
}

/**
 * Builds the JSON body that asks the payer to confirm a recurrence, for `POST /solicrec` of the Pix API (R3). It sends
 * nothing. The errors are those of {@link buildRecurrence}.
 */
export function buildConfirmation(fields: ConfirmationInput): string {
  const read = new Reader("pixAutomatic.buildConfirmation", CONFIRMATION, fields);
  const id = read.id();
  const expiresAt = read.required("expiresAt");
  if (parseDay(TIME.exec(expiresAt)?.[1]) === undefined) {
    throw read.bad("expiresAt", "R10");
  }
  const document = read.document(read.required("payerTaxId"), "R11");
  const ispb = read.required("ispb");
  if (!ISPB.test(ispb)) {
    throw read.bad("ispb", "R11");
  }
  const account = read.account();
  const payer = `${read.member("agencia", "branch", "R11", 4)}${account},${document}`;
  const calendar = `"calendario":{"dataExpiracaoSolicitacao":"${expiresAt}"}`;
  return `{${id},${calendar},"destinatario":{${payer},"ispbParticipante":"${ispb}"}}`;
}

/**
 * Builds the JSON body of a charge of a recurrence, for `PUT /cobr/{txid}` or `POST /cobr` of the Pix API (R3). It
 * sends nothing. The errors are those of {@link buildRecurrence}.
 */
export function buildCharge(fields: RecurringChargeInput): string {
  const read = new Reader("pixAutomatic.buildCharge", CHARGE, fields);
  const id = read.id();
  const amount = money(read.positive("amount", "R7", read.required("amount")));
  const dueDate = read.day("dueDate", read.required("dueDate"));
  const account = read.account();
  const types = ["CORRENTE", "POUPANCA", "PAGAMENTO"];
  const type = read.choice("accountType", "R12", types, read.required("accountType"));
  const branch = read.member("agencia", "branch", "R11", 4);
  const flag = read.optional("adjustToBusinessDay") ?? "true";
  const adjust = read.choice("adjustToBusinessDay", "R13", ["true", "false"], flag);
  const start = `{${id},${read.member("infoAdicional", "message", "R4", 140)}`;
  const middle = `"calendario":{"dataDeVencimento":"${dueDate}"},"valor":{"original":${amount}}`;
  const receiver = `"recebedor":{${branch}${account},"tipoConta":"${type}"}`;
  return `${start}${middle},"ajusteDiaUtil":${adjust},${receiver}}`;
}

/** Reads the fields both notices have (R14). */
function notice(read: BodyReader, node: Node): RecurrenceNotice {
  const end = read.child(node, "encerramento");
  const rejection = read.child(end, "rejeicao");
  const why = Object.keys(rejection).length > 0 ? rejection : read.child(end, "cancelamento");
  return {
    recurrenceId: read.text(node, "idRec"),
    status: read.text(node, "status"),
    reasonCode: read.optional(why, "codigo"),
    reason: read.optional(why, "descricao"),
  };
}

/**
 * The recurrences of a notification, in order (R15). Throws {@link BrasilInterfaceError} (`invalid_input`) for a body
 * that is not the JSON of a recurrence notification.
 */
export function getRecurrences(body: string): RecurrenceNotice[] {
  const read = new BodyReader("pixAutomatic.getRecurrences", "R14");
  const items = read.list(read.parse(body), "recs", "R15");
  if (items === undefined) {
    throw read.bad("recs", "R15");
  }
  return items.map((item) => notice(read, item));
}

/** The recurring charges of a notification, in order (R16). The errors are those of {@link getRecurrences}. */
export function getCharges(body: string): RecurringChargeNotice[] {
  const read = new BodyReader("pixAutomatic.getCharges", "R14");
  const items = read.list(read.parse(body), "cobsr", "R16");
  if (items === undefined) {
    throw read.bad("cobsr", "R16");
  }
  return items.map((item) => ({
    ...notice(read, item),
    txid: read.text(item, "txid"),
    amount: read.optionalAmount(read.child(item, "valor"), "original"),
  }));
}
