import { pixPayment } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  // The core refuses a field that is missing or wrong. An empty input leaves the field out.
  'pixPayment.buildRefund': ({ record }) =>
    pixPayment.buildRefund(
      Object.fromEntries(
        Object.entries(record).filter(([, text]) => text !== ''),
      ) as unknown as pixPayment.RefundInput,
    ),
  'pixPayment.getPayments': (i) => pixPayment.getPayments(i.value),
  'pixPayment.getRefunds': (i) => pixPayment.getRefunds(i.value),
  'pixPayment.getCharges': (i) => pixPayment.getCharges(i.value),
} satisfies AreaRunners;
