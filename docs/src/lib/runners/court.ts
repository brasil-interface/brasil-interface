import { court } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export const noInput = ['court.list'];

export default {
  'court.isValid': (i) => court.isValid(i.value),
  'court.get': (i) => court.get(i.value),
  'court.list': () => court.list(),
} satisfies AreaRunners;
