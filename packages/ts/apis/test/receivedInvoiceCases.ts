import { Buffer } from "node:buffer";
import { generateKeyPairSync, X509Certificate } from "node:crypto";
import { readFileSync } from "node:fs";
import { gzipSync } from "node:zlib";
import { getByKey, getByNsu, listSince } from "../src/domains/receivedInvoice.js";
import { encryptedKey, issue, pemOf } from "./certificates.js";
import { repoRoot } from "./replay.js";

// The cases that every language must answer alike: how to read them is in `about`, at the top of the file.

export type Fn = "listSince" | "getByNsu" | "getByKey";
type Fields = Record<string, unknown>;

/** The error a case wants. */
export interface Failure {
  readonly kind: string;
  readonly rule?: string;
  readonly field: string | null;
  readonly retryAfter?: number;
  readonly says?: readonly string[];
  readonly saysNot?: readonly string[];
}

interface Text {
  readonly text?: string;
  readonly replace?: readonly (readonly [string, string])[];
  readonly fill?: readonly [string, string, number];
  readonly padTo?: number;
}

interface Document extends Text {
  readonly nsu?: string | null;
  readonly schema?: string | null;
  readonly content?: string;
}

interface ReplyText extends Text {
  readonly documents?: readonly Document[];
  readonly status?: number;
  readonly headers?: Record<string, string>;
}

/** A call with these arguments. */
export interface ArgumentCase {
  readonly id: string;
  readonly fn: Fn;
  readonly needs?: readonly string[];
  readonly request: Fields | null;
  readonly options?: Fields;
  readonly expect: { readonly error?: Failure; readonly sends?: string };
}

interface AddressCase {
  readonly id: string;
  readonly request: Fields;
  readonly options: Fields;
  readonly expect: { readonly error?: Failure; readonly url?: string };
}

interface Expected {
  readonly error?: Failure;
  readonly returns?: unknown;
}

interface ReplyCase {
  readonly id: string;
  readonly request?: Fields;
  readonly reply: ReplyText;
  readonly expect: { readonly [F in Fn]?: Expected };
}

interface Cases {
  readonly values: { readonly taxId: string; readonly key: string };
  readonly secrets: readonly string[];
  readonly request: {
    readonly method: string;
    readonly path: string;
    readonly headers: Record<string, string>;
    readonly body: string;
  };
  readonly base: { readonly options: Fields; readonly request: Fields } & Record<Fn, Fields>;
  readonly pemTexts: Record<string, string>;
  readonly texts: Record<string, string>;
  readonly arguments: readonly ArgumentCase[];
  readonly addresses: readonly AddressCase[];
  readonly replies: readonly ReplyCase[];
}

type Run = (request: unknown, options?: unknown) => Promise<unknown>;

const FILE = new URL("spec/domains/receivedInvoice/cases.json", repoRoot());
const all = JSON.parse(readFileSync(FILE, "utf8")) as Cases;
/** All but the ones that OpenSSL, and so Node.js, answers in another way. */
export const cases: Cases = {
  ...all,
  arguments: all.arguments.filter(({ needs = [] }) => !needs.includes("checksVersion")),
};
export const FUNCTIONS = { listSince, getByNsu, getByKey } as Record<Fn, Run>;

const root = issue("Invented Company Root", "ca");
const middle = issue("Invented Company CA", "ca", root);
export const company = issue("EMPRESA INVENTADA:12ABC34501DE35", "client", middle);
const stranger = issue("OUTRA EMPRESA INVENTADA", "client", middle);
export const serverRoot = issue("Invented Server Root", "ca");
export const companyRootPem = root.certPem;
const weak = issue(
  "EMPRESA FRACA INVENTADA",
  "client",
  middle,
  generateKeyPairSync("rsa", { modulusLength: 1024 }),
);

const TBS = /^(?<head>.{8})30/u;
const FIRST_BYTES = /\n.{20}/u;
const PEMS: Record<string, string> = {
  ...cases.pemTexts,
  root: root.certPem,
  middle: middle.certPem,
  company: company.certPem,
  serverRoot: serverRoot.certPem,
  brokenMiddle: middle.certPem.replace(FIRST_BYTES, "\nAAAA"),
  damaged: pemOf(
    Buffer.from(
      new X509Certificate(company.certPem).raw.toString("hex").replace(TBS, "$<head>31"),
      "hex",
    ),
  ),
  damagedKey: keyWith("0420", 33, (byte) => (byte % 2 === 0 ? byte + 1 : byte - 1)),
  badCurveKey: keyWith("2a8648ce3d030107", 7, () => 9),
  weak: weak.certPem,
  weakKey: weak.keyPem,
  companyKey: company.keyPem,
  strangerKey: stranger.keyPem,
  companyKeyEncrypted: encryptedKey(company),
  rsaKey: generateKeyPairSync("rsa", { modulusLength: 2048 })
    .privateKey.export({ type: "pkcs8", format: "pem" })
    .toString(),
};

/** `companyKey` with one byte of its DER, `after` the first of these ones, changed. */
function keyWith(first: string, after: number, change: (byte: number) => number): string {
  const der = company.key.export({ type: "pkcs8", format: "der" });
  const at = der.indexOf(Buffer.from(first, "hex")) + after;
  der.writeUInt8(change(der.readUInt8(at)), at);
  const lines = der.toString("base64").match(/.{1,64}/gu) ?? [];
  return ["-----BEGIN PRIVATE KEY-----", ...lines, "-----END PRIVATE KEY-----", ""].join("\n");
}

function named(from: Record<string, string>, name: string): string {
  const found = from[name];
  if (found === undefined) {
    throw new Error(`the cases have no ${name}`);
  }
  return found;
}

/** The fields, with the text of each PEM in the place of its names. */
function filled(fields: Fields): Fields {
  return Object.fromEntries(
    Object.entries(fields).map(([name, value]) => {
      const names = (value as { pem?: readonly string[] } | null)?.pem;
      return [name, names === undefined ? value : names.map((each) => named(PEMS, each)).join("")];
    }),
  );
}

export function requestOf(fn: Fn, change: Fields | null = {}): Fields | null {
  return change === null ? null : filled({ ...cases.base.request, ...cases.base[fn], ...change });
}

export function optionsOf(baseUrl: string, change: Fields = {}): Fields {
  return filled({ baseUrl, ...cases.base.options, ...change });
}

export function addressOptions(change: Fields): Fields {
  return filled(change);
}

function textOf({ text = "", replace = [], fill, padTo = 0 }: Text): string {
  let made = cases.texts[text] ?? text;
  for (const [from, to] of replace) {
    if (!made.includes(from)) {
      throw new Error(`the text has no ${from}`);
    }
    made = made.replace(from, () => to);
  }
  if (fill !== undefined) {
    const [mark, by, times] = fill;
    made = made.replace(mark, () => by.repeat(times));
  }
  return made + " ".repeat(Math.max(0, padTo - Buffer.byteLength(made)));
}

function attribute(name: string, value: string | null): string {
  return value === null ? "" : ` ${name}="${value}"`;
}

function zipped(document: Document): string {
  const { nsu = "000000000000007", schema = "x_v1.01.xsd" } = document;
  const content = document.content ?? gzipSync(textOf(document)).toString("base64");
  return `<docZip${attribute("NSU", nsu)}${attribute("schema", schema)}>${content}</docZip>`;
}

export function replyOf(reply: ReplyText): {
  status: number;
  headers: Record<string, string>;
  body: string;
} {
  const { documents = [], status = 200, headers = {} } = reply;
  const body = textOf(reply).replaceAll("{documents}", () => documents.map(zipped).join(""));
  return { status, headers, body };
}

/** What a call must give, with the text of each document in the place of `sent`. */
export function expectedOf(expected: Expected, { documents = [] }: ReplyText): Expected {
  function read(each: Fields, i: number): Fields {
    return each["xml"] === "sent" ? { ...each, xml: textOf(documents[i] ?? {}) } : each;
  }
  const returns = expected.returns as
    | (Fields & { documents?: readonly Fields[] })
    | null
    | undefined;
  if (returns === null || returns === undefined) {
    return expected;
  }
  return {
    returns:
      returns.documents === undefined
        ? read(returns, 0)
        : { ...returns, documents: returns.documents.map(read) },
  };
}

/** One line from the middle of a PEM, enough to know it by. */
function lineOf(pem: string): string {
  return pem.split("\n")[1] ?? "";
}

export const SECRETS = [
  ...cases.secrets,
  ...[company.keyPem, stranger.keyPem, company.certPem].map(lineOf),
];
