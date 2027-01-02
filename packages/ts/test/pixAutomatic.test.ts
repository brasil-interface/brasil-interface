import { expect, test } from "vitest";
import { pixAutomatic } from "../src/index.js";

const ID = "RR1234567820240115abcdefghijk";

test("a recurrence is JSON that reads back", () => {
  const body = pixAutomatic.buildRecurrence({
    contract: "63100862",
    payerTaxId: "123.456.789-09",
    payerName: "Fulano de Tal",
    startDate: "2024-04-01",
    frequency: "MENSAL",
    retryPolicy: "NAO_PERMITE",
    minimumAmount: "50",
  });
  expect(JSON.parse(body)).toEqual({
    vinculo: { contrato: "63100862", devedor: { cpf: "12345678909", nome: "Fulano de Tal" } },
    calendario: { dataInicial: "2024-04-01", periodicidade: "MENSAL" },
    valor: { valorMinimoRecebedor: "50.00" },
    politicaRetentativa: "NAO_PERMITE",
  });
});

test("the id of a recurrence is trimmed in a charge", () => {
  const body = pixAutomatic.buildCharge({
    recurrenceId: ` ${ID} `,
    amount: "106.07",
    dueDate: "2024-04-15",
    account: "012682",
    accountType: "CORRENTE",
  });
  expect(JSON.parse(body)).toMatchObject({ idRec: ID, ajusteDiaUtil: true });
  expect(pixAutomatic.getRecurrenceInfo(` ${ID} `).createdOn).toBe("2024-01-15");
});

test("a rejection says why", () => {
  const encerramento = { rejeicao: { codigo: "AP13", descricao: "Rejeitada pelo pagador" } };
  const body = JSON.stringify({ recs: [{ idRec: ID, status: "REJEITADA", encerramento }] });
  expect(pixAutomatic.getRecurrences(body)).toEqual([
    {
      recurrenceId: ID,
      status: "REJEITADA",
      reasonCode: "AP13",
      reason: "Rejeitada pelo pagador",
    },
  ]);
});

test.each([`R${ID}`, `${ID}a`, `x ${ID}`, `${ID} x`])("%s is not a recurrence id (R1)", (value) => {
  expect(pixAutomatic.isValidRecurrenceId(value)).toBe(false);
});

test("the expiry of a confirmation is one RFC 3339 time, with nothing around it (R10)", () => {
  const fields = {
    recurrenceId: ID,
    expiresAt: "2026-08-20T12:17:11.926Z",
    payerTaxId: "12345678909",
    ispb: "91193552",
    account: "012682",
  };
  expect(JSON.parse(pixAutomatic.buildConfirmation(fields))).toMatchObject({
    calendario: { dataExpiracaoSolicitacao: fields.expiresAt },
  });
  for (const expiresAt of [
    `1${fields.expiresAt}`,
    ` ${fields.expiresAt}`,
    `${fields.expiresAt}Z`,
  ]) {
    expect(() => pixAutomatic.buildConfirmation({ ...fields, expiresAt })).toThrow(
      expect.objectContaining({ field: "expiresAt", rule: "pixAutomatic.R10" }),
    );
  }
});
