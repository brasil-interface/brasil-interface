import { sped } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export const noInput: string[] = [];

export default {
  'sped.checkStructure': (i) => sped.checkStructure(i.value),
} satisfies AreaRunners;
