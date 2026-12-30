import type { PresetChip } from '../runner-presets';

const chips: PresetChip[] = [
  { label: 'CPF 172.868.097-25', patch: { value: 'Paciente com CPF 172.868.097-25 e tel. 11 91234-5678' } },
  { label: 'CNPJ 12.ABC.345/01DE-35', patch: { value: 'cnpj=12.ABC.345/01DE-35;cpf=17286809725' } },
  { label: '172.868.097-26', patch: { value: '172.868.097-26' } },
];

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'documentScan.find': chips,
  'documentScan.mask': chips,
});
