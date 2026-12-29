import type { PresetChip } from '../runner-presets';

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'nfeRejection.isValid': [
    { label: '204', patch: { value: '204' } },
    { label: '998', patch: { value: '998' } },
  ],
  'nfeRejection.get': [
    { label: '204 (Duplicidade)', patch: { value: '204' } },
    { label: '100 (Autorizado)', patch: { value: '100' } },
    { label: '301 (Denegado)', patch: { value: '301' } },
  ],
});
