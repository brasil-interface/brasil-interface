import { describe, expect, it } from "vitest";
import { nfseDps } from "../src/index.js";
import { thrown } from "./helpers.js";

/** Every message starts with the function and says something. */
const PARSE_MESSAGE = /^nfseDps\.parseId: ./u;
const BUILD_MESSAGE = /^nfseDps\.buildId: ./u;

const VALID: nfseDps.NfseDpsIdInput = {
  municipalityCode: "3550308",
  inscType: "2",
  insc: "47300005000101",
  series: "1",
  number: "1",
};

describe("nfseDps", () => {
  it("validates v1.01 numeric and v1.02 alphanumeric DPS IDs", () => {
    expect(nfseDps.isValidId("DPS355030824730000500010100001000000000000001")).toBe(true);
    expect(nfseDps.isValidId("DPS3550308212ABC34501DE3500001000000000000001")).toBe(true);
    expect(nfseDps.isValidId("DPS355030810001234567890900001000000000000001")).toBe(true);
    expect(nfseDps.isValidId("DPS355030811111234567890900001000000000000001")).toBe(false);
    expect(nfseDps.isValidId("")).toBe(false);
  });

  it("parses and builds DPS IDs", () => {
    expect(nfseDps.parseId("DPS355030824730000500010100001000000000000001")).toEqual({
      municipalityCode: "3550308",
      inscType: "2",
      insc: "47300005000101",
      series: "00001",
      number: "000000000000001",
    });
    expect(nfseDps.parseId("DPS355030810001234567890900001000000000000001").insc).toBe(
      "12345678909",
    );
    expect(() => nfseDps.parseId("bad")).toThrow();
    expect(nfseDps.buildId(VALID)).toBe("DPS355030824730000500010100001000000000000001");
    expect(nfseDps.buildId({ ...VALID, insc: "12abc34501de35" })).toBe(
      "DPS3550308212ABC34501DE3500001000000000000001",
    );
    expect(nfseDps.buildId({ ...VALID, inscType: "1", insc: "12345678909" })).toBe(
      "DPS355030810001234567890900001000000000000001",
    );
  });

  it("rejects malformed buildId inputs", () => {
    for (const bad of [
      null,
      [],
      "bad",
      { ...VALID, extra: "x" },
      { ...VALID, municipalityCode: 123 },
      { ...VALID, municipalityCode: "355030" },
      { ...VALID, inscType: "1", insc: "123" },
      { ...VALID, inscType: "2", insc: "123" },
      { ...VALID, inscType: "3" },
      { ...VALID, series: "123456" },
      { ...VALID, number: "" },
    ]) {
      expect(() => nfseDps.buildId(bad as nfseDps.NfseDpsIdInput)).toThrow();
    }
  });

  it("ignores spaces and letter case in an id", () => {
    const id = "DPS3550308212ABC34501DE3500001000000000000001";
    expect(nfseDps.isValidId(" dps 3550308 2 12abc34501de35 00001 000000000000001 ")).toBe(true);
    expect(nfseDps.parseId(id.toLowerCase()).insc).toBe("12ABC34501DE35");
  });

  it.each([
    "DPS3550308247300005000101000010000000000000011",
    "DPS35503082473000050001010000100000000000001",
    "XDPS355030824730000500010100001000000000000001",
    "DPS355030834730000500010100001000000000000001",
    "DPS-355030824730000500010100001000000000000001",
  ])("refuses %s, which has text around the id or a wrong part", (id) => {
    expect(nfseDps.isValidId(id)).toBe(false);
    expect(thrown(() => nfseDps.parseId(id))).toMatchObject({
      kind: "invalid_input",
      function: "nfseDps.parseId",
      message: expect.stringMatching(PARSE_MESSAGE),
      rule: "nfseDps.R1",
      field: null,
    });
  });

  it.each([
    { municipalityCode: "355030" },
    { municipalityCode: "35503081" },
    { municipalityCode: "A3550308" },
    { inscType: "3" },
    { inscType: "" },
    { inscType: "1", insc: "1234567890" },
    { inscType: "1", insc: "123456789090" },
    { inscType: "1", insc: "A12345678909" },
    { insc: "4730000500010" },
    { insc: "473000050001011" },
    { insc: "-47300005000101" },
    { insc: "47300005000101-" },
    { series: "" },
    { series: "123456" },
    { series: "A1" },
    { series: "1A" },
    { number: "" },
    { number: "1234567890123456" },
    { number: "A1" },
    { number: "1A" },
  ])("buildId refuses a field of the wrong size or alphabet: %o", (change) => {
    expect(thrown(() => nfseDps.buildId({ ...VALID, ...change }))).toMatchObject({
      kind: "invalid_input",
      function: "nfseDps.buildId",
      message: expect.stringMatching(BUILD_MESSAGE),
      rule: "nfseDps.R3",
      field: null,
    });
  });

  it("buildId takes the longest series and number without padding", () => {
    expect(nfseDps.buildId({ ...VALID, series: "12345", number: "123456789012345" })).toBe(
      "DPS355030824730000500010112345123456789012345",
    );
  });

  it.each<[string, unknown, string, string]>([
    ["a null record", null, "fields", "nfseDps.R3"],
    ["a list", [], "fields", "nfseDps.R3"],
    ["a text", "bad", "fields", "nfseDps.R3"],
    ["an undeclared field", { ...VALID, serie: "1" }, "serie", "C-OPT-1"],
    ...Object.keys(VALID).flatMap((name) => [
      [`a missing ${name}`, { ...VALID, [name]: undefined }, name, "nfseDps.R3"] as [
        string,
        unknown,
        string,
        string,
      ],
      [`a number as ${name}`, { ...VALID, [name]: 1 }, name, "nfseDps.R3"] as [
        string,
        unknown,
        string,
        string,
      ],
    ]),
  ])("buildId names the field and the rule of %s", (_what, fields, field, rule) => {
    expect(thrown(() => nfseDps.buildId(fields as nfseDps.NfseDpsIdInput))).toMatchObject({
      kind: "invalid_argument",
      function: "nfseDps.buildId",
      message: expect.stringMatching(BUILD_MESSAGE),
      rule,
      field,
    });
  });
});
