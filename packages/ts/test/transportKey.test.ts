import { describe, expect, it } from "vitest";
import { cteKey, mdfeKey } from "../src/index.js";
import { thrown } from "./helpers.js";

const CTE = "35260747300005000101570010000000011000000010";
const MDFE = "35260747300005000101580010000000011000000014";
const NFE = "35260747300005000101550010000000011000000013";
const FIELDS = {
  uf: "35",
  yearMonth: "2026-07",
  issuer: "47300005000101",
  series: "1",
  number: "1",
  emissionType: "1",
  numericCode: "00000001",
};

describe.each([
  { area: cteKey, domain: "cteKey", key: CTE, other: MDFE, model: "57" },
  { area: mdfeKey, domain: "mdfeKey", key: MDFE, other: CTE, model: "58" },
])("$domain", ({ area, domain, key, other, model }) => {
  it("accepts its own key and refuses a wrong digit, another model and a value that is not text", () => {
    expect(area.isValid(key)).toBe(true);
    expect(area.isValid(`${key.slice(0, 43)}9`)).toBe(false);
    expect(area.isValid(other)).toBe(false);
    expect(area.isValid(NFE)).toBe(false);
    expect(area.isValid(null as unknown as string)).toBe(false);
  });

  it("formats and parses without checking the digit", () => {
    const wrong = `${key.slice(0, 43)}9`;
    expect(area.format(wrong)).toBe(wrong.match(/.{4}/gu)?.join(" "));
    expect(area.parse(` ${area.format(wrong)} `)).toBe(wrong);
  });

  it.each([
    [key.slice(1), "R1"],
    ["1".repeat(257), "R1"],
    [key.replace("3526", "35-26"), "R2"],
    [`A${key.slice(1)}`, "R4"],
    [NFE, "R5"],
  ])("names the rule %s breaks", (value, rule) => {
    expect(thrown(() => area.parse(value))).toMatchObject({
      kind: "invalid_input",
      function: `${domain}.parse`,
      rule: `${domain}.${rule}`,
    });
  });

  it("reads the fields of a valid key only", () => {
    expect(area.getInfo(key)).toEqual({
      ...FIELDS,
      model,
      series: "001",
      number: "000000001",
      checkDigit: key.slice(43),
    });
    expect(thrown(() => area.getInfo(`${key.slice(0, 43)}9`))).toMatchObject({
      kind: "invalid_check_digit",
      rule: `${domain}.R6`,
    });
  });
});

describe("build", () => {
  const cte = { ...FIELDS, model: "57" };

  it("pads the fields and computes the digit", () => {
    expect(cteKey.build(cte)).toBe(CTE);
    expect(mdfeKey.build(FIELDS)).toBe(MDFE);
  });

  it.each([
    ["47.300.005/0001-01", "47300005000101"],
    ["12.abc.345/01de-35", "12ABC34501DE35"],
    ["172.868.097-25", "00017286809725"],
    ["00017286809725", "00017286809725"],
    ["00000000000191", "00000000000191"],
    ["11222335000170", "11222335000170"],
  ])("takes the CNPJ or CPF %s", (issuer, expected) => {
    expect(cteKey.getInfo(cteKey.build({ ...cte, issuer })).issuer).toBe(expected);
  });

  it.each([
    ["uf", "20", "R12"],
    ["uf", "40", "R12"],
    ["uf", "4A", "R12"],
    ["uf", "355", "R12"],
    ["uf", "135", "R12"],
    ["yearMonth", "2008-12", "R13"],
    ["yearMonth", "2026-13", "R13"],
    ["yearMonth", "2026-07-01", "R13"],
    ["yearMonth", "92026-07", "R13"],
    ["issuer", "00000000000000", "R14"],
    ["issuer", "00117286809725", "R14"],
    ["model", "55", "R5"],
    ["model", "toString", "R5"],
    ["series", "1000", "R15"],
    ["number", "000", "R15"],
    ["emissionType", "2", "R16"],
    ["emissionType", "", "R16"],
    ["emissionType", "13", "R16"],
    ["numericCode", "1", "R17"],
    ["number", 1, "R11"],
    ["uf", undefined, "R11"],
    ["serie", "1", "C-OPT-1"],
  ])("refuses %s = %s", (field, value, rule) => {
    expect(thrown(() => cteKey.build({ ...cte, [field]: value }))).toMatchObject({
      kind: "invalid_argument",
      function: "cteKey.build",
      rule: rule.startsWith("C-") ? rule : `cteKey.${rule}`,
      field,
    });
  });

  it("refuses the first wrong field, a model for an MDF-e and a value that is not an object", () => {
    expect(thrown(() => mdfeKey.build({ ...FIELDS, number: "0", numericCode: "x" }))).toMatchObject(
      { rule: "mdfeKey.R15", field: "number" },
    );
    expect(thrown(() => mdfeKey.build(cte))).toMatchObject({ rule: "C-OPT-1", field: "model" });
    expect(thrown(() => mdfeKey.build({ ...FIELDS, yearMonth: "2011-12" }))).toMatchObject({
      rule: "mdfeKey.R13",
    });
    expect(thrown(() => mdfeKey.build(null as never))).toMatchObject({
      rule: "mdfeKey.R11",
      field: "fields",
    });
  });

  it("fits the series of an MDF-e to the issuer (R18)", () => {
    const person = { ...FIELDS, issuer: "17286809725" };
    expect(mdfeKey.build({ ...person, series: "920" })).toHaveLength(44);
    expect(mdfeKey.build({ ...person, emissionType: "3" })).toHaveLength(44);
    for (const fields of [person, { ...FIELDS, series: "969" }]) {
      expect(thrown(() => mdfeKey.build(fields))).toMatchObject({
        rule: "mdfeKey.R18",
        field: "series",
      });
    }
    expect(cteKey.build({ ...cte, issuer: "17286809725" })).toHaveLength(44);
  });
});
