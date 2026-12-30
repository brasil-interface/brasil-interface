import { nfeCheck } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'nfeCheck.expectedTotal': (i) => {
    const raw = JSON.parse(i.value) as {
      productsTotalCents: number;
      discountCents: number;
      icmsDesonCents: number;
      additionsCents: number;
    };
    return nfeCheck.expectedTotal(
      Number(raw.productsTotalCents),
      Number(raw.discountCents),
      Number(raw.icmsDesonCents),
      Number(raw.additionsCents),
    );
  },
  'nfeCheck.check': (i) => nfeCheck.check(JSON.parse(i.value) as nfeCheck.NfeCheckInput),
  'nfeCheck.checkItem': (i) => nfeCheck.checkItem(JSON.parse(i.value) as nfeCheck.NfeCheckItemInput),
} satisfies AreaRunners;
