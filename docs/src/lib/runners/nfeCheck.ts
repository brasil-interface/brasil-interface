import { nfeCheck } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'nfeCheck.expectedTotal': (i) =>
    nfeCheck.expectedTotal(
      Number(i.productsTotalCents),
      Number(i.discountCents),
      Number(i.icmsDesonCents),
      Number(i.additionsCents),
    ),
  'nfeCheck.check': (i) =>
    nfeCheck.check(
      i.accessKey,
      i.issuerCnpj,
      i.recipientDocument,
      Number(i.productsTotalCents),
      Number(i.discountCents),
      Number(i.icmsDesonCents),
      Number(i.additionsCents),
      Number(i.invoiceTotalCents),
    ),
  'nfeCheck.checkItem': (i) =>
    nfeCheck.checkItem(
      i.ncmCode,
      i.cfopCode,
      i.taxSituation,
      Number(i.quantity),
      Number(i.unitPriceCents),
      Number(i.itemTotalCents),
    ),
} satisfies AreaRunners;
