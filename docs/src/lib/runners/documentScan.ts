import { documentScan } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'documentScan.find': (i) => documentScan.find(i.value),
  'documentScan.mask': (i) => documentScan.mask(i.value),
} satisfies AreaRunners;
