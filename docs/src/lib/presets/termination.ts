import type { PresetChip } from '../runner-presets';

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'termination.calculate': [
    {
      label: 'Dispensa sem justa causa',
      patch: {
        value:
          '{"grossSalary":"3000.00","admissionDate":"2024-01-15","terminationDate":"2026-06-15","terminationType":"dismissal_without_cause","noticeMode":"indemnified","fgtsBalance":"7200.00"}',
      },
    },
  ],
});
