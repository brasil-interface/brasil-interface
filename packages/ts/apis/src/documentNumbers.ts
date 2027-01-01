/** CNPJ, CPF and NF-e key checks (cnpj.R7, cpf, nfeKey). `apis` does not depend on `core`, so it has its own. */

import { trimmed, withinCap } from "./text.js";

const CNPJ = /^[0-9A-Z]{12}[0-9]{2}$/u;
const CPF = /^(?!(?<digit>[0-9])\k<digit>{10}$)[0-9]{11}$/u;
const NFE_KEY = /^[0-9]{6}[0-9A-Z]{12}[0-9]{26}$/u;
const LOWER = /[a-z]/gu;

function bare(value: unknown, separators: RegExp): string {
  const text = withinCap(value) ? trimmed(value) : "";
  return text.replace(separators, "").replace(LOWER, (c) => c.toUpperCase());
}

/** The mod-11 digit of `body`. The weights start at 2 on the right and start again after `cycle` characters. */
function checkDigit(body: string, cycle: number): string {
  const last = body.length - 1;
  const sum = [...body].reduce(
    (total, c, i) => total + (c.charCodeAt(0) - 48) * (((last - i) % cycle) + 2),
    0,
  );
  const rest = sum % 11;
  return String(rest < 2 ? 0 : 11 - rest);
}

/** Whether the last `count` characters are the check digits of what comes before each one. */
function digitsMatch(text: string, count: number, cycle: number): boolean {
  const { length } = text;
  return Array.from({ length: count }, (_, i) => length - count + i).every(
    (at) => text.charAt(at) === checkDigit(text.slice(0, at), cycle),
  );
}

/** The 14 characters of a valid CNPJ, letters included, else undefined. */
export function cnpjOf(value: unknown): string | undefined {
  const text = bare(value, /[ ./-]/gu);
  return CNPJ.test(text) && digitsMatch(text, 2, 8) ? text : undefined;
}

/** The 11 digits of a valid CPF, else undefined. */
export function cpfOf(value: unknown): string | undefined {
  const text = bare(value, /[ .-]/gu);
  return CPF.test(text) && digitsMatch(text, 2, 10) ? text : undefined;
}

/** The 44 characters of a valid NF-e key, of any model, else undefined. */
export function nfeKeyOf(value: unknown): string | undefined {
  const text = bare(value, / /gu);
  return NFE_KEY.test(text) && digitsMatch(text, 1, 8) ? text : undefined;
}
