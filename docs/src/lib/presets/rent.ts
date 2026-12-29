import type { PresetChip } from '../runner-presets';

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'rent.adjust': [
    // The IPCA of 2003, from BCB SGS series 433.
    { label: '1000.00 + IPCA 2003', patch: { record: { amount: '1000.00', monthlyRates: '2.25, 1.57, 1.23, 0.97, 0.61, -0.15, 0.20, 0.34, 0.78, 0.29, 0.34, 0.52' } } },
    { label: '1000.00 + 12 × 1%', patch: { record: { amount: '1000.00', monthlyRates: '1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1' } } },
  ],
});
