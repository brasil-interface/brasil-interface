import type { PresetChip } from '../runner-presets';

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'testPerson.fromSeed': ['1', '2', '42'].map((value) => ({ label: value, patch: { value } })),
});
