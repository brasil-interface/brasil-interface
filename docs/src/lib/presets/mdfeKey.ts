import type { PresetChip } from '../runner-presets';

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'mdfeKey.isValid': [
    { label: '35260747300005000101580010000000011000000014', patch: { value: '35260747300005000101580010000000011000000014' } },
    { label: '35260747300005000101580010000000011000000015', patch: { value: '35260747300005000101580010000000011000000015' } },
  ],
  'mdfeKey.format': [{ label: '35260747300005000101580010000000011000000014', patch: { value: '35260747300005000101580010000000011000000014' } }],
  'mdfeKey.parse': [{ label: '3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014', patch: { value: '3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014' } }],
  'mdfeKey.getInfo': [{ label: '35260747300005000101580010000000011000000014', patch: { value: '35260747300005000101580010000000011000000014' } }],
  'mdfeKey.build': [
    {
      label: '35260747300005000101580010000000011000000014',
      patch: {
        record: {
          uf: '35',
          yearMonth: '2026-07',
          issuer: '47300005000101',
          series: '1',
          number: '1',
          emissionType: '1',
          numericCode: '00000001',
        },
      },
    },
  ],
});
