import { pixAutomatic } from '@brasil-interface/core';
import type { AreaRunners, RunInput } from '../runner';

/** The text inputs that are filled. An empty one leaves the field out, and the core refuses one that is required. */
function filled<T>({ record }: RunInput): T {
  return Object.fromEntries(Object.entries(record).filter(([, text]) => text !== '')) as T;
}

export default {
  'pixAutomatic.isValidRecurrenceId': (i) => pixAutomatic.isValidRecurrenceId(i.value),
  'pixAutomatic.getRecurrenceInfo': (i) => pixAutomatic.getRecurrenceInfo(i.value),
  'pixAutomatic.buildRecurrence': (i) => pixAutomatic.buildRecurrence(filled(i)),
  'pixAutomatic.buildConfirmation': (i) => pixAutomatic.buildConfirmation(filled(i)),
  'pixAutomatic.buildCharge': (i) => pixAutomatic.buildCharge(filled(i)),
  'pixAutomatic.getRecurrences': (i) => pixAutomatic.getRecurrences(i.value),
  'pixAutomatic.getCharges': (i) => pixAutomatic.getCharges(i.value),
} satisfies AreaRunners;
