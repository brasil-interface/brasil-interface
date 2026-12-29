import { testPerson } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  // An empty value is no seed, and the core refuses it.
  'testPerson.fromSeed': ({ value }) => testPerson.fromSeed(value.trim() === '' ? Number.NaN : Number(value)),
} satisfies AreaRunners;
