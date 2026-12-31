import { ibsCbs } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

/** A number from a text input. An empty one is not a number, so the core refuses it instead of reading 0. */
function number(text = ''): number {
  return text.trim() === '' ? Number.NaN : Number(text);
}

export default {
  'ibsCbs.effectiveRate': ({ record }) =>
    ibsCbs.effectiveRate(number(record.nominalRate), number(record.reductionRate)),
  'ibsCbs.calculate': ({ record }) =>
    ibsCbs.calculate({
      baseCents: number(record.baseCents),
      cbsRate: number(record.cbsRate),
      ibsUfRate: number(record.ibsUfRate),
      ibsMunRate: number(record.ibsMunRate),
      reductionRate: number(record.reductionRate),
    }),
} satisfies AreaRunners;
