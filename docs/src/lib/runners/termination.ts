import { termination } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export const noInput: string[] = [];

export default {
  'termination.calculate': (i) => termination.calculate(JSON.parse(i.value) as termination.TerminationInput),
} satisfies AreaRunners;
