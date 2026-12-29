import { BrasilInterfaceError } from "../errors.js";
import * as cnpj from "./cnpj.js";
import * as cpf from "./cpf.js";

const MAX_CODE_POINTS = 1_000_000; // documentScan.R1
const LONE_SURROGATE = /\p{Cs}/u; // C-NORM-1: a valid pair is one code point, not Cs
// R2 to R4: a CNPJ (group 1) or a CPF, each printed separator optional, with no ASCII letter or digit next to it.
const CANDIDATE =
  /(?<![0-9A-Za-z])(?:([0-9A-Za-z]{2}\.?[0-9A-Za-z]{3}\.?[0-9A-Za-z]{3}\/?[0-9A-Za-z]{4}-?[0-9]{2})|[0-9]{3}\.?[0-9]{3}\.?[0-9]{3}-?[0-9]{2})(?![0-9A-Za-z])/gu;
const ZEROS = /^0+$/u;
const CNPJ_MASK = "**.***.***/****-**"; // R9: no source gives a CNPJ mask, so nothing shows (DEC-403)

/** A CPF or CNPJ that {@link find} found in a text. */
export interface DocumentMatch {
  /** `cpf` or `cnpj`. */
  type: string;
  /** The canonical form: 11 digits, or 14 characters in upper case. */
  value: string;
  /** Position of the first character, in code points, from zero. A JS string index counts UTF-16 units instead. */
  start: number;
  /** Position right after the last character, in code points. */
  end: number;
}

/** A match with its place as JS string indices. */
interface Found {
  type: string;
  value: string;
  from: number;
  to: number;
}

function codePoints(text: string): number {
  let count = 0;
  for (const _ of text) {
    count++;
  }
  return count;
}

function checkText(fn: string, text: unknown): void {
  let problem: string | undefined;
  if (typeof text !== "string") {
    problem = "text is not a string";
  } else if (text.length > MAX_CODE_POINTS && codePoints(text) > MAX_CODE_POINTS) {
    problem = "text is over 1,000,000 code points";
  } else if (LONE_SURROGATE.test(text)) {
    problem = "text has a lone surrogate";
  }
  if (problem !== undefined) {
    throw new BrasilInterfaceError("invalid_input", fn, `${fn}: ${problem}`, {
      rule: "documentScan.R1",
    });
  }
}

/** The matches of a text, left to right (R5, R6). */
function scan(fn: string, text: string): Found[] {
  checkText(fn, text);
  const found: Found[] = [];
  const candidate = new RegExp(CANDIDATE);
  for (let m = candidate.exec(text); m !== null; m = candidate.exec(text)) {
    const [type, area] = m[1] === undefined ? (["cpf", cpf] as const) : (["cnpj", cnpj] as const);
    const value = area.parse(m[0]);
    if (area.isValid(value) && !ZEROS.test(value)) {
      found.push({ type, value, from: m.index, to: candidate.lastIndex });
    } else {
      candidate.lastIndex = m.index + 1;
    }
  }
  return found;
}

/**
 * Lists the valid CPFs and CNPJs in a text, in text order. A document written in another form, such as with spaces, is
 * not found, and about 1 in 100 other 11-digit numbers passes as a CPF.
 * Throws {@link BrasilInterfaceError} (`invalid_input`) for a value that is not text or is over 1,000,000 code points.
 */
export function find(text: string): DocumentMatch[] {
  let index = 0;
  let position = 0;
  return scan("documentScan.find", text).map(({ type, value, from, to }) => {
    const start = position + codePoints(text.slice(index, from));
    index = to;
    position = start + to - from;
    return { type, value, start, end: position };
  });
}

/**
 * Returns the text with each valid CPF as `***.ddd.ddd-**` and each valid CNPJ as `**.***.***\/****-**`. The rest does
 * not change. Throws {@link BrasilInterfaceError} (`invalid_input`) as {@link find} does.
 */
export function mask(text: string): string {
  let index = 0;
  let out = "";
  for (const { type, value, from, to } of scan("documentScan.mask", text)) {
    out += text.slice(index, from);
    out += type === "cpf" ? cpf.format(value, { obfuscate: true }) : CNPJ_MASK;
    index = to;
  }
  return out + text.slice(index);
}
