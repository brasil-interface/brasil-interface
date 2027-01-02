import { describe, expect, it } from "vitest";
import { nfeCheck } from "../src/index.js";

/** Every message starts with the function and says something. */
const MESSAGE = /^nfeCheck\.\w+: ./u;

const NFE = {
  accessKey: "35260747300005000101550010000000011000000013",
  issuerCnpj: "47300005000101",
  recipientDocument: "",
  productsTotalCents: 100,
  discountCents: 0,
  icmsDesonCents: 0,
  additionsCents: 0,
  invoiceTotalCents: 100,
};

describe("nfeCheck", () => {
  it("computes expectedTotal per MOC 7.0 W16-10", () => {
    expect(nfeCheck.expectedTotal(10_000, 500, 200, 1700)).toBe(11_000);
    expect(() => nfeCheck.expectedTotal(-1, 0, 0, 0)).toThrow();
  });

  it("checks access key, issuer, recipient, and totals", () => {
    expect(
      nfeCheck.check({
        accessKey: "35260747300005000101550010000000011000000013",
        issuerCnpj: "47.300.005/0001-01",
        recipientDocument: "",
        productsTotalCents: 10_000,
        discountCents: 500,
        icmsDesonCents: 0,
        additionsCents: 500,
        invoiceTotalCents: 10_000,
      }),
    ).toEqual([]);
    expect(
      nfeCheck.check({
        accessKey: "35260747300005000101550010000000011000000013",
        issuerCnpj: "11.222.333/0001-81",
        recipientDocument: "",
        productsTotalCents: 10_000,
        discountCents: 0,
        icmsDesonCents: 0,
        additionsCents: 0,
        invoiceTotalCents: 10_000,
      }),
    ).toEqual(["issuer_key_mismatch"]);
  });

  it("checks item NCM, CFOP, CST/CSOSN, and decimal item total with R$ 0.01 tolerance", () => {
    expect(
      nfeCheck.checkItem({
        ncmCode: "01012100",
        cfopCode: "5102",
        taxSituation: "000",
        quantity: "2.5",
        unitPrice: "10.00",
        itemTotalCents: 2500,
      }),
    ).toEqual([]);
    expect(
      nfeCheck.checkItem({
        ncmCode: "01012100",
        cfopCode: "5102",
        taxSituation: "101",
        quantity: "3",
        unitPrice: "0.3333",
        itemTotalCents: 100,
      }),
    ).toEqual([]);
    expect(
      nfeCheck.checkItem({
        ncmCode: "01012100",
        cfopCode: "5102",
        taxSituation: "000",
        quantity: "2",
        unitPrice: "10.00",
        itemTotalCents: 2001,
      }),
    ).toEqual([]);
    expect(
      nfeCheck.checkItem({
        ncmCode: "01012100",
        cfopCode: "5102",
        taxSituation: "000",
        quantity: "2",
        unitPrice: "10.00",
        itemTotalCents: 1999,
      }),
    ).toEqual([]);
    expect(
      nfeCheck.checkItem({
        ncmCode: "01012100",
        cfopCode: "5102",
        taxSituation: "000",
        quantity: "2",
        unitPrice: "10.00",
        itemTotalCents: 2002,
      }),
    ).toEqual(["item_total_mismatch"]);
    expect(
      nfeCheck.checkItem({
        ncmCode: "00000000",
        cfopCode: "9999",
        taxSituation: "99",
        quantity: "2",
        unitPrice: "10.00",
        itemTotalCents: 2500,
      }),
    ).toEqual(["invalid_ncm", "invalid_cfop", "invalid_tax_situation", "item_total_mismatch"]);
    for (const bad of [
      { quantity: 1 as unknown as string, unitPrice: "10.00", itemTotalCents: 1000 },
      { quantity: "1,5", unitPrice: "10.00", itemTotalCents: 1500 },
      { quantity: "123456789012", unitPrice: "1", itemTotalCents: 0 },
      { quantity: "1.12345", unitPrice: "1", itemTotalCents: 0 },
      { quantity: "1", unitPrice: "1.00", itemTotalCents: -1 },
    ]) {
      expect(
        nfeCheck.checkItem({
          ncmCode: "01012100",
          cfopCode: "5102",
          taxSituation: "000",
          ...bad,
        }),
      ).toEqual(["invalid_amount"]);
    }
    expect(
      nfeCheck.checkItem({
        ncmCode: "01012100",
        cfopCode: "5102",
        taxSituation: "000",
        quantity: "1",
        unitPrice: "0.005",
        itemTotalCents: 0,
      }),
    ).toEqual([]);
    expect(
      nfeCheck.checkItem({
        ncmCode: "01012100",
        cfopCode: "5102",
        taxSituation: "000",
        quantity: "3",
        unitPrice: "0.005",
        itemTotalCents: 2,
      }),
    ).toEqual([]);
    expect(
      nfeCheck.check({
        accessKey: "35260747300005000101550010000000011000000013",
        issuerCnpj: "47.300.005/0001-01",
        recipientDocument: "123",
        productsTotalCents: -1,
        discountCents: 0,
        icmsDesonCents: 0,
        additionsCents: 0,
        invoiceTotalCents: 0,
      }),
    ).toEqual(["invalid_recipient_document", "negative_amount"]);
    expect(
      nfeCheck.check({
        accessKey: "bad",
        issuerCnpj: "bad",
        recipientDocument: "",
        productsTotalCents: 100,
        discountCents: 0,
        icmsDesonCents: 0,
        additionsCents: 0,
        invoiceTotalCents: 99,
      }),
    ).toEqual(["invalid_access_key", "invalid_issuer_cnpj", "total_mismatch"]);
  });

  it("refuses a field the record does not have and names it", () => {
    const error = { kind: "invalid_argument", rule: "C-OPT-1", field: "totalCents" };
    expect(() => nfeCheck.check({ totalCents: 1 } as never)).toThrow(
      expect.objectContaining({ ...error, function: "nfeCheck.check" }),
    );
    expect(() => nfeCheck.checkItem({ totalCents: 1 } as never)).toThrow(
      expect.objectContaining({ ...error, function: "nfeCheck.checkItem" }),
    );
  });

  it.each([null, undefined, "nfe", []])("refuses %j as the record", (bad) => {
    const message: unknown = expect.stringMatching(MESSAGE);
    const error = { kind: "invalid_argument", message, field: "fields" };
    expect(() => nfeCheck.check(bad as never)).toThrow(
      expect.objectContaining({ ...error, function: "nfeCheck.check", rule: "nfeCheck.R3" }),
    );
    expect(() => nfeCheck.checkItem(bad as never)).toThrow(
      expect.objectContaining({ ...error, function: "nfeCheck.checkItem", rule: "nfeCheck.R4" }),
    );
  });

  it.each([
    ["a CPF", "172.868.097-25", []],
    ["a CNPJ", "47.300.005/0001-01", []],
    ["spaces only", "  ", []],
    ["a CPF with a wrong digit", "172.868.097-26", ["invalid_recipient_document"]],
  ])("reads %s as the recipient (nfeCheck.R3)", (_what, recipientDocument, issues) => {
    expect(nfeCheck.check({ ...NFE, recipientDocument })).toEqual(issues);
  });

  it("takes only whole cents, from zero (nfeCheck.R1)", () => {
    for (const bad of [0.5, -1, "1"] as number[]) {
      expect(nfeCheck.check({ ...NFE, additionsCents: bad })).toEqual(["negative_amount"]);
      expect(() => nfeCheck.expectedTotal(100, 0, 0, bad)).toThrow(
        expect.objectContaining({ kind: "invalid_input", rule: "nfeCheck.R1" }),
      );
    }
  });

  it("rounds an item total down when the rest is under one half (nfeCheck.R4)", () => {
    const item = { ncmCode: "01012100", cfopCode: "5102", taxSituation: "000", quantity: "1" };
    const rounded = { ...item, unitPrice: "0.014" };
    expect(nfeCheck.checkItem({ ...rounded, itemTotalCents: 0 })).toEqual([]);
    expect(nfeCheck.checkItem({ ...rounded, itemTotalCents: 3 })).toEqual(["item_total_mismatch"]);
  });
});
