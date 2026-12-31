import { nfeCheck } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

/** A number from a text input. An empty one is not a number, so the core refuses it instead of reading 0. */
function number(text = ''): number {
  return text.trim() === '' ? Number.NaN : Number(text);
}

export default {
  'nfeCheck.expectedTotal': ({ record }) =>
    nfeCheck.expectedTotal(
      number(record.productsTotalCents),
      number(record.discountCents),
      number(record.icmsDesonCents),
      number(record.additionsCents),
    ),
  'nfeCheck.check': ({ record }) =>
    nfeCheck.check({
      accessKey: record.accessKey ?? '',
      issuerCnpj: record.issuerCnpj ?? '',
      recipientDocument: record.recipientDocument ?? '',
      productsTotalCents: number(record.productsTotalCents),
      discountCents: number(record.discountCents),
      icmsDesonCents: number(record.icmsDesonCents),
      additionsCents: number(record.additionsCents),
      invoiceTotalCents: number(record.invoiceTotalCents),
    }),
  'nfeCheck.checkItem': ({ record }) =>
    nfeCheck.checkItem({
      ncmCode: record.ncmCode ?? '',
      cfopCode: record.cfopCode ?? '',
      taxSituation: record.taxSituation ?? '',
      quantity: record.quantity ?? '',
      unitPrice: record.unitPrice ?? '',
      itemTotalCents: number(record.itemTotalCents),
    }),
} satisfies AreaRunners;
