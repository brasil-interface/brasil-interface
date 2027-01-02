// What a JavaScript caller can pass where TypeScript would stop a typed one (C-OPT-1, C-OPT-2).
import { describe, expect, it } from "vitest";
import * as core from "../src/index.js";
import { BrasilInterfaceError, cnpj, cpf, voterId } from "../src/index.js";
import { thrown } from "./helpers.js";

const CNPJ = "12ABC34501DE35";
/** Every message starts with the function and says something. */
const MESSAGE = /^voterId\.isValid: ./u;
const BAD = { kind: "invalid_argument", field: "options" };

describe("an options value", () => {
  it.each(["strict", 1, true, ["mode"], new Map([["mode", "strict"]])])(
    "is refused when it is %o",
    (options) => {
      expect(thrown(() => voterId.isValid("000000000108", options as never))).toMatchObject({
        ...BAD,
        function: "voterId.isValid",
        message: expect.stringMatching(MESSAGE),
      });
    },
  );

  it("names the unknown key and the bad option", () => {
    const format = cpf.format as (value: string, options: unknown) => string;
    expect(thrown(() => format("17286809725", { mask: true }))).toMatchObject({ field: "mask" });
    expect(thrown(() => format("17286809725", { obfuscate: "yes" }))).toMatchObject({
      field: "obfuscate",
    });
  });
});

describe("a function with no options", () => {
  it("works in map and filter, which pass the index", () => {
    expect([CNPJ, CNPJ].map(cnpj.format)).toEqual(["12.ABC.345/01DE-35", "12.ABC.345/01DE-35"]);
    expect([CNPJ, "x"].filter(cnpj.isValid)).toEqual([CNPJ]);
  });
});

describe("BrasilInterfaceError", () => {
  it("has the five fields of C-ERR-3", () => {
    const e = new BrasilInterfaceError("invalid_input", "cpf.parse", "m", { rule: "cpf.R2" });
    expect({ ...e }).toMatchObject({
      kind: "invalid_input",
      function: "cpf.parse",
      rule: "cpf.R2",
      field: null,
    });
    expect(e.message).toBe("m");
  });
});

describe("an option with a value of the wrong type or outside its set (C-OPT-2)", () => {
  const key = "172868097";
  const calls: readonly [string, string, (options: never) => unknown][] = [
    ["boleto.generate", "formatted", core.boleto.generate],
    ["cep.generate", "formatted", core.cep.generate],
    ["cnpj.generate", "formatted", core.cnpj.generate],
    ["cpf.generate", "formatted", core.cpf.generate],
    ["ie.generate", "formatted", core.ie.generate],
    ["legalProcess.generate", "formatted", core.legalProcess.generate],
    ["licensePlate.generate", "formatted", core.licensePlate.generate],
    ["licensePlate.generate", "plateFormat", core.licensePlate.generate],
    ["phone.generate", "formatted", core.phone.generate],
    ["pis.generate", "formatted", core.pis.generate],
    ["rg.generate", "formatted", core.rg.generate],
    ["rg.isValid", "checkDigit", (options) => core.rg.isValid(key, "SP", options)],
    ["cpf.format", "obfuscate", (options) => core.cpf.format(key, options)],
    ["ie.isValid", "mode", (options) => core.ie.isValid(key, "SP", options)],
    ["vin.isValid", "mode", (options) => core.vin.isValid(key, options)],
    ["voterId.isValid", "mode", (options) => core.voterId.isValid(key, options)],
    [
      "currency.convertToWords",
      "fourteen",
      (options) => core.currency.convertToWords("1", options),
    ],
  ];

  it.each(calls)("names %s and %s", (fn, name, call) => {
    for (const value of ["yes", 1, {}]) {
      expect(thrown(() => call({ [name]: value } as never))).toMatchObject({
        kind: "invalid_argument",
        function: fn,
        rule: "C-OPT-2",
        field: name,
      });
    }
    expect(thrown(() => call({ [`${name}s`]: true } as never))).toMatchObject({
      kind: "invalid_argument",
      function: fn,
      rule: "C-OPT-1",
      field: `${name}s`,
    });
  });
});
