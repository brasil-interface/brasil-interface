import { cteKey } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'cteKey.isValid': (i) => cteKey.isValid(i.value),
  'cteKey.format': (i) => cteKey.format(i.value),
  'cteKey.parse': (i) => cteKey.parse(i.value),
  'cteKey.getInfo': (i) => cteKey.getInfo(i.value),
  // The preset names every field, and the core refuses a wrong one.
  'cteKey.build': (i) => cteKey.build(i.record as unknown as cteKey.CteKeyInput),
} satisfies AreaRunners;
