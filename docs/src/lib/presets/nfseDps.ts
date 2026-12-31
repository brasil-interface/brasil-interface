import type { PresetChip } from '../runner-presets';

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'nfseDps.isValidId': [
    { label: 'Valid CNPJ DPS', patch: { value: 'DPS355030824730000500010100001000000000000001' } },
  ],
  'nfseDps.parseId': [
    { label: 'Valid CNPJ DPS', patch: { value: 'DPS355030824730000500010100001000000000000001' } },
  ],
});
