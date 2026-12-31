import type { PresetChip } from '../runner-presets';

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'court.isValid': [
    { label: '8.26 (TJSP)', patch: { value: '8.26' } },
    { label: '406 (TRF6)', patch: { value: '406' } },
    { label: '5-02 (TRT2)', patch: { value: '5-02' } },
  ],
  'court.get': [
    { label: '8.26 (TJSP)', patch: { value: '8.26' } },
    { label: '6.26 (TRE-SP)', patch: { value: '6.26' } },
  ],
});
