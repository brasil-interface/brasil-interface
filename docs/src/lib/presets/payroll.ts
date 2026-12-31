import type { PresetChip } from '../runner-presets';

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'payroll.calculateInss': [
    { label: 'R$ 6000.00 (2026-06)', patch: { value: '{"grossSalary":"6000.00","month":"2026-06"}' } },
  ],
  'payroll.calculateIrpf': [
    { label: 'R$ 6000.00 (2026-06)', patch: { value: '{"grossSalary":"6000.00","month":"2026-06"}' } },
  ],
  'payroll.calculateFgts': [
    { label: 'R$ 6000.00', patch: { value: '{"grossSalary":"6000.00"}' } },
  ],
  'payroll.calculateSalary': [
    { label: 'R$ 6000.00 (2026-06)', patch: { value: '{"grossSalary":"6000.00","month":"2026-06"}' } },
  ],
});
