import { expect, test } from "vitest";
import { pixCharge, pixPayment } from "../src/index.js";

const PIX = {
  endToEndId: "E12345678202009091221abcdef12345",
  valor: "110.00",
  horario: "2020-09-09T20:15:00.358Z",
};

test("a refund is JSON that reads back", () => {
  const description = 'Troco "devolvido" \\';
  expect(JSON.parse(pixPayment.buildRefund({ amount: "7.9", description }))).toEqual({
    valor: "7.90",
    descricao: description,
  });
});

test("half of a surrogate pair is not text", () => {
  for (const description of ["a\ud800", "\udc00b"]) {
    expect(() => pixPayment.buildRefund({ amount: "1.00", description })).toThrow(
      expect.objectContaining({ kind: "invalid_argument", rule: "pixPayment.R1" }),
    );
  }
  expect(pixPayment.buildRefund({ amount: "1.00", description: "😀" })).toContain("😀");
});

test("a payment and its refunds come from the same body", () => {
  const refund = {
    id: "1",
    rtrId: "D12345678202009091221abcdf098765",
    valor: "10.00",
    horario: { solicitacao: PIX.horario },
    status: "EM_PROCESSAMENTO",
  };
  const body = JSON.stringify({ pix: [PIX, { ...PIX, devolucoes: [refund] }] });
  expect(pixPayment.getPayments(body)).toHaveLength(2);
  expect(pixPayment.getRefunds(body)).toMatchObject([
    { endToEndId: PIX.endToEndId, refundId: "1", nature: "ORIGINAL", settledAt: null },
  ]);
});

test("the body of a charge that was built is not a notification", () => {
  const body = pixCharge.buildImmediate({ receiver: "cobranca@example.com", amount: "1.00" });
  expect(() => pixPayment.getPayments(body)).toThrow(
    expect.objectContaining({ kind: "invalid_input", rule: "pixPayment.R6" }),
  );
});

test("a body has up to 1,000,000 characters, counted as code points", () => {
  const start = '{"pix":[],"x":"';
  const body = `${start}${"😀".repeat(1_000_000 - start.length - 2)}"}`;
  expect(pixPayment.getPayments(body)).toEqual([]);
  expect(() => pixPayment.getPayments(`${body} `)).toThrow(
    expect.objectContaining({ kind: "invalid_input", rule: "pixPayment.R5" }),
  );
});
