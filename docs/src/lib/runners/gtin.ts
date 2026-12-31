import { gtin } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'gtin.isValid': (i) => gtin.isValid(i.value),
  'gtin.getInfo': (i) => gtin.getInfo(i.value),
} satisfies AreaRunners;
