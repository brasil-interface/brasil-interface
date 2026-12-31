import type { PresetChip } from '../runner-presets';

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'ibsCbs.effectiveRate': [
    { label: '0,9%', patch: { record: { nominalRate: '9000', reductionRate: '0' } } },
    { label: '0,9%, pRedAliq 60%', patch: { record: { nominalRate: '9000', reductionRate: '600000' } } },
  ],
  'ibsCbs.calculate': [
    {
      label: 'R$ 1.000,00',
      patch: {
        record: { baseCents: '100000', cbsRate: '9000', ibsUfRate: '1000', ibsMunRate: '0', reductionRate: '0' },
      },
    },
  ],
});
