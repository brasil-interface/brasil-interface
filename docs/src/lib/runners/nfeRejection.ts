import { nfeRejection } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'nfeRejection.isValid': (i) => nfeRejection.isValid(i.value),
  'nfeRejection.get': (i) => nfeRejection.get(i.value),
} satisfies AreaRunners;
