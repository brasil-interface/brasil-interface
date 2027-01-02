import { expect, test } from "vitest";
import { pixCharge } from "../src/index.js";

const CHARGE = {
  receiver: "cobranca@example.com",
  amount: "37.00",
  dueDate: "2026-07-31",
  payerTaxId: "11222333000181",
  payerName: "Empresa de Alimentos SA",
};

test("an immediate charge is JSON that reads back", () => {
  const payerName = 'Ana "Naná" \\ Souza';
  const { dueDate: _, ...fields } = { ...CHARGE, payerName };
  expect(JSON.parse(pixCharge.buildImmediate(fields))).toEqual({
    calendario: { expiracao: 86_400 },
    devedor: { cnpj: "11222333000181", nome: payerName },
    valor: { original: "37.00" },
    chave: CHARGE.receiver,
  });
});

test("a charge with a due date is JSON that reads back", () => {
  const body = pixCharge.buildDue({
    ...CHARGE,
    ...{ fineType: "2", fineValue: "2", interestType: "3", interestValue: "1" },
    ...{ discountType: "1", discountValue: "5.5", discountDate: "2026-07-20" },
  });
  expect(JSON.parse(body).valor).toEqual({
    original: "37.00",
    multa: { modalidade: 2, valorPerc: "2.00" },
    juros: { modalidade: 3, valorPerc: "1.00" },
    desconto: { modalidade: 1, descontoDataFixa: [{ data: "2026-07-20", valorPerc: "5.50" }] },
  });
});

test("an error names the field and the rule", () => {
  expect(() => pixCharge.buildDue({ ...CHARGE, discountDate: "2026-07-20" })).toThrow(
    expect.objectContaining({
      kind: "invalid_argument",
      function: "pixCharge.buildDue",
      field: "discountDate",
      rule: "pixCharge.R15",
    }),
  );
});

test("the closed days are not changed", () => {
  const closed = Object.freeze(["2026-08-03", "2026-07-31"]);
  expect(pixCharge.getLastPaymentDate("2026-07-31", 0, closed)).toBe("2026-08-04");
});

test("a record that is not an object names fields and the shape rule", () => {
  for (const fields of [null, undefined, [], "x"]) {
    for (const build of [pixCharge.buildImmediate, pixCharge.buildDue]) {
      expect(() => build(fields as never)).toThrow(
        expect.objectContaining({
          kind: "invalid_argument",
          field: "fields",
          rule: "pixCharge.R3",
        }),
      );
    }
  }
});

test("a state whose holidays are on hold has no last payment date (R17)", () => {
  expect(() => pixCharge.getLastPaymentDate("2026-07-31", 0, [], { uf: "ES" })).toThrow(
    expect.objectContaining({
      kind: "unsupported",
      function: "pixCharge.getLastPaymentDate",
      rule: "pixCharge.R17",
    }),
  );
});
