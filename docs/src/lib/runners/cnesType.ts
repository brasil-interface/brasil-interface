import { cnesType } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export const noInput = ['cnesType.list'];

export default {
  'cnesType.isValid': (i) => cnesType.isValid(i.value),
  'cnesType.get': (i) => cnesType.get(i.value),
  'cnesType.list': () => cnesType.list(),
} satisfies AreaRunners;
