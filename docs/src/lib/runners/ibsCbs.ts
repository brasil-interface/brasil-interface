import { ibsCbs } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'ibsCbs.effectiveRate': (i) => {
    const raw = JSON.parse(i.value) as { nominalRate: number; reductionRate: number };
    return ibsCbs.effectiveRate(Number(raw.nominalRate), Number(raw.reductionRate));
  },
  'ibsCbs.calculate': (i) => ibsCbs.calculate(JSON.parse(i.value) as ibsCbs.IbsCbsInput),
} satisfies AreaRunners;
