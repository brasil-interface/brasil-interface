import { type PresetChip, BOLETO_47 } from '../runner-presets';

/** The barcode of BOLETO_47. */
const BARCODE_44 = '00196100000000123450000001234567890123456789';

export default (c: Record<string, string>): Record<string, PresetChip[]> => ({
  'boleto.isValid': [
    { label: c.boleto47 ?? 'Boleto 47', patch: { value: BOLETO_47 } },
    { label: c.badDv ?? 'Bad DV', patch: { value: `${BOLETO_47.slice(0, -1)}9` } },
  ],
  'boleto.parse': [
    { label: c.boleto44 ?? 'Barcode 44', patch: { value: BARCODE_44 } },
  ],
  'boleto.getInfo': [{ label: c.boletoDate ?? 'Boleto 47', patch: { value: BOLETO_47, asOf: '2025-02-22' } }],
  'boleto.format': [{ label: c.boleto44 ?? 'Barcode 44', patch: { value: BARCODE_44 } }],
});
