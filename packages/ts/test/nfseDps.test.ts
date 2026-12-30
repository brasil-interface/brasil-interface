import { describe, expect, it } from "vitest";
import { nfseDps } from "../src/index.js";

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
});
