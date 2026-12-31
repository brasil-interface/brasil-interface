import type { PresetChip } from '../runner-presets';

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'cnesType.isValid': [
    { label: '01', patch: { value: '01' } },
    { label: '1', patch: { value: '1' } },
    { label: '73', patch: { value: '73' } },
    { label: '99', patch: { value: '99' } },
  ],
  'cnesType.get': [
    { label: '01 (Posto de Saúde)', patch: { value: '01' } },
    { label: '22 (Consultório)', patch: { value: '22' } },
    { label: '73 (Pronto Atendimento)', patch: { value: '73' } },
    { label: '99 (inválido)', patch: { value: '99' } },
  ],
});
