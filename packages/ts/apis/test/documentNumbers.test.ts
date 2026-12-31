import { describe, expect, it } from "vitest";
import * as cnpj from "../../src/domains/cnpj.js";
import * as cpf from "../../src/domains/cpf.js";
import * as nfeKey from "../../src/domains/nfeKey.js";
import { cnpjOf, cpfOf, nfeKeyOf } from "../src/documentNumbers.js";

/** Two invented keys, of the models 55 and 65. */
const KEYS = [
  "35261211222333000181550010000000011000000018",
  "35261211222333000181650010000000011000000010",
];

/** The value, and the same one with each of its characters changed. */
function variants(value: string): string[] {
  return [
    value,
    ` ${value}\u00a0`,
    value.toLowerCase(),
    `${value}0`,
    ...Array.from(
      value,
      (c, i) => `${value.slice(0, i)}${c === "1" ? "2" : "1"}${value.slice(i + 1)}`,
    ),
    ...[".", "-", "/", " ", "_"].map((c) => `${value.slice(0, 3)}${c}${value.slice(3)}`),
  ];
}

const VALUES = [
  ...["12ABC34501DE35", "11222333000181", "00000000000000", "12345678909", "52998224725"],
  ...["00000000000", "11111111111", ...KEYS, "", "x".repeat(300)],
  ...Array.from({ length: 50 }, () => [cnpj.generate(), cpf.generate()]).flat(),
].flatMap(variants);

describe("document numbers", () => {
  it.each([
    ["CNPJ", cnpjOf, cnpj],
    ["CPF", cpfOf, cpf],
    ["NF-e key", nfeKeyOf, nfeKey],
  ])("reads a %s as the core package does", (_, read, core) => {
    for (const value of VALUES) {
      expect([value, read(value)]).toEqual([
        value,
        core.isValid(value) ? core.parse(value) : undefined,
      ]);
    }
    expect(read(12_345_678_909)).toBeUndefined();
  });
});
