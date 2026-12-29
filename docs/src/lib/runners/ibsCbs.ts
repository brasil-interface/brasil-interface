import { ibsCbs } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'ibsCbs.effectiveRate': (i) =>
    ibsCbs.effectiveRate(Number(i.nominalRate), Number(i.reductionRate)),
  'ibsCbs.calculate': (i) =>
    ibsCbs.calculate(
      Number(i.baseCents),
      Number(i.cbsRate),
      Number(i.ibsUfRate),
      Number(i.ibsMunRate),
      Number(i.reductionRate),
    ),
} satisfies AreaRunners;
