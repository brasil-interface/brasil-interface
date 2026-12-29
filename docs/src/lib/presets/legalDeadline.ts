import type { PresetChip } from '../runner-presets';

function chip(label: string, record: Record<string, string>): PresetChip {
  return { label, patch: { record } };
}

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'legalDeadline.getCivilDueDate': [
    chip('2026-03-02 + 15', { date: '2026-03-02', days: '15', closedDays: '2026-03-19', uf: '', federalCourt: 'false' }),
    chip('2026-07-08 + 1 (SP)', { date: '2026-07-08', days: '1', closedDays: '', uf: 'SP', federalCourt: 'false' }),
    chip('2025-12-19 + 5', { date: '2025-12-19', days: '5', closedDays: '', uf: '', federalCourt: 'false' }),
  ],
  'legalDeadline.getCriminalDueDate': [
    chip('2026-03-06 + 5', { date: '2026-03-06', days: '5', closedDays: '', uf: '', federalCourt: 'false' }),
  ],
  'legalDeadline.getUrgentCriminalDueDate': [
    chip('2025-12-17 + 5', { date: '2025-12-17', days: '5', closedDays: '', uf: '', federalCourt: 'false' }),
  ],
  'legalDeadline.getAdministrativeDueDate': [
    chip('2026-03-02 + 10', { date: '2026-03-02', days: '10', closedDays: '', uf: '' }),
    chip('2026-04-11 + 10', { date: '2026-04-11', days: '10', closedDays: '', uf: '' }),
  ],
});
