import { legalDeadline } from '@brasil-interface/core';
import type { AreaRunners, RunInput } from '../runner';

/** The trimmed text of one input. */
function field({ record }: RunInput, name: string): string {
  return (record[name] ?? '').trim();
}

/** The arguments from the text inputs. What the text does not fit goes on as it is, and the core refuses it. */
function args(i: RunInput): [string, number, string[]] {
  const days = field(i, 'days');
  const closed = field(i, 'closedDays');
  return [
    field(i, 'date'),
    days === '' ? Number.NaN : Number(days),
    closed === '' ? [] : closed.split(',').map((day) => day.trim()),
  ];
}

/** The named options from the text inputs. An empty input leaves the option out. */
function options(i: RunInput, names: string[]): Record<string, never> {
  const flags: Record<string, unknown> = { '': undefined, true: true, false: false };
  const entries = names.map((name) => {
    const text = field(i, name);
    return [name, text in flags ? flags[text] : text];
  });
  return Object.fromEntries(entries);
}

export default {
  'legalDeadline.getCivilDueDate': (i) =>
    legalDeadline.getCivilDueDate(...args(i), options(i, ['uf', 'federalCourt'])),
  'legalDeadline.getCriminalDueDate': (i) =>
    legalDeadline.getCriminalDueDate(...args(i), options(i, ['uf', 'federalCourt'])),
  'legalDeadline.getUrgentCriminalDueDate': (i) =>
    legalDeadline.getUrgentCriminalDueDate(...args(i), options(i, ['uf', 'federalCourt'])),
  'legalDeadline.getAdministrativeDueDate': (i) =>
    legalDeadline.getAdministrativeDueDate(...args(i), options(i, ['uf'])),
} satisfies AreaRunners;
