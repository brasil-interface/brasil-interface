import { rent } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'rent.adjust': ({ record: { amount = '', monthlyRates = '' } }) =>
    rent.adjust(amount, monthlyRates.split(',').map((rate) => rate.trim())),
} satisfies AreaRunners;
