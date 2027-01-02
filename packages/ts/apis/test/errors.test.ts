import { afterEach, describe, expect, it, vi } from "vitest";
import { BrasilInterfaceApiError } from "../src/errors.js";
import { bcbPtax, camara, cep, ibge, siconfi, tceSp, transferegov } from "../src/index.js";
import { refusal } from "./calls.js";

describe("BrasilInterfaceApiError", () => {
  it("keeps the cause it is given, and names its class", () => {
    const cause = new Error("ECONNRESET");
    const error = new BrasilInterfaceApiError("network", "svc.fn", "svc.fn: the request failed", {
      cause,
    });
    expect(error.cause).toBe(cause);
    expect(error.name).toBe("BrasilInterfaceApiError");
  });
});

describe("an error before any request (C-ERR-3, C-NORM-8, C-OPT-1, C-OPT-2)", () => {
  afterEach(() => vi.restoreAllMocks());

  const LONG = "A".repeat(257);
  // Over 256 code points and not valid text: the length is checked first.
  const BOTH = `${"A".repeat(256)}\ud800`;
  const REVENUE = { municipality: "alfa", year: 2024, month: 1 };
  const RGF = { year: 2024, period: 1, entityCode: 35 };

  it.each<[string, () => Promise<unknown>, string, string, string]>([
    [
      "options that are text",
      () => ibge.listRegions("x" as never),
      "invalid_argument",
      "options",
      "C-OPT-1",
    ],
    [
      "a wrong baseUrl",
      () => ibge.listRegions({ baseUrl: 5 as never }),
      "invalid_argument",
      "baseUrl",
      "C-OPT-2",
    ],
    [
      "a wrong userAgent",
      () => ibge.listRegions({ userAgent: 5 as never }),
      "invalid_argument",
      "userAgent",
      "C-OPT-2",
    ],
    [
      "a wrong timeout",
      () => ibge.listRegions({ timeout: "5" as never }),
      "invalid_argument",
      "timeout",
      "C-OPT-2",
    ],
    [
      "cep options that are text",
      () => cep.getAddressInfo("01001000", "x" as never),
      "invalid_argument",
      "options",
      "C-OPT-1",
    ],
    [
      "a long city",
      () => cep.getInfoByAddress("SP", LONG, "Paulista"),
      "invalid_input",
      "city",
      "cep.R13",
    ],
    [
      "a city that is no text",
      () => cep.getInfoByAddress("SP", 5 as never, "Paulista"),
      "invalid_input",
      "city",
      "C-NORM-1",
    ],
    [
      "a long currency",
      () => bcbPtax.getRate(BOTH, "2024-03-15"),
      "invalid_argument",
      "currency",
      "bcbPtax.R1",
    ],
    [
      "a long bill type",
      () => camara.listBills(BOTH, 2023),
      "invalid_argument",
      "billType",
      "camara.R3",
    ],
    [
      "a long power",
      () => siconfi.getRgf({ ...RGF, power: BOTH }),
      "invalid_argument",
      "power",
      "siconfi.R5",
    ],
    [
      "a CNPJ that is no text",
      () => transferegov.listActionPlans({ beneficiaryCnpj: 5 as never }),
      "invalid_argument",
      "beneficiaryCnpj",
      "transferegov.R1",
    ],
    [
      "a municipality that is no text",
      () => tceSp.listRevenues({ ...REVENUE, municipality: 5 as never }),
      "invalid_argument",
      "municipality",
      "tceSp.R2",
    ],
    [
      "a month that is no number",
      () => tceSp.listRevenues({ ...REVENUE, month: "1" as never }),
      "invalid_argument",
      "month",
      "tceSp.R2",
    ],
  ])("for %s has its kind, field, rule and some text", async (_, call, ...wanted) => {
    expect(await refusal(call)).toEqual([...wanted, 0]);
  });
});
