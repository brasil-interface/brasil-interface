import type { PresetChip } from '../runner-presets';

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'cteKey.isValid': [
    { label: '35260747300005000101570010000000011000000010', patch: { value: '35260747300005000101570010000000011000000010' } },
    { label: '35260747300005000101570010000000011000000011', patch: { value: '35260747300005000101570010000000011000000011' } },
  ],
  'cteKey.format': [{ label: '35260747300005000101570010000000011000000010', patch: { value: '35260747300005000101570010000000011000000010' } }],
  'cteKey.parse': [{ label: '3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010', patch: { value: '3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010' } }],
  'cteKey.getInfo': [{ label: '35260747300005000101570010000000011000000010', patch: { value: '35260747300005000101570010000000011000000010' } }],
  'cteKey.build': [
    {
      label: '35260747300005000101570010000000011000000010',
      patch: {
        record: {
          uf: '35',
          yearMonth: '2026-07',
          issuer: '47300005000101',
          model: '57',
          series: '1',
          number: '1',
          emissionType: '1',
          numericCode: '00000001',
        },
      },
    },
  ],
});
