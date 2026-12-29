import { pixCharge } from '@brasil-interface/core';
import type { AreaRunners, RunInput } from '../runner';

/** The text inputs that are filled. An empty one leaves the field out. */
function filled({ record }: RunInput): Record<string, string> {
  return Object.fromEntries(Object.entries(record).filter(([, text]) => text !== ''));
}

export default {
  'pixCharge.isValidTxid': (i) => pixCharge.isValidTxid(i.value),
  // The core refuses a field that is missing or wrong.
  'pixCharge.buildImmediate': (i) =>
    pixCharge.buildImmediate(filled(i) as unknown as pixCharge.ImmediateChargeInput),
  'pixCharge.buildDue': (i) => pixCharge.buildDue(filled(i) as unknown as pixCharge.DueChargeInput),
  'pixCharge.getLastPaymentDate': (i) => {
    const { dueDate = '', validityDays, closedDays, uf } = filled(i);
    return pixCharge.getLastPaymentDate(
      dueDate.trim(),
      validityDays === undefined ? Number.NaN : Number(validityDays),
      (closedDays ?? '').split(',').flatMap((day) => day.trim() || []),
      uf === undefined ? {} : { uf },
    );
  },
} satisfies AreaRunners;
