import { freight } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

/** The arguments from the text inputs. What the text does not fit goes on as it is, and the core refuses it. */
export default {
  'freight.calculate': ({ record }) => {
    const field = (name: string): string => (record[name] ?? '').trim();
    const emptyReturnKm = field('emptyReturnKm');
    return freight.calculate({
      date: field('date'),
      table: field('table'),
      cargo: field('cargo'),
      axles: field('axles') === '' ? Number.NaN : Number(field('axles')),
      distanceKm: field('distanceKm'),
      ...(emptyReturnKm === '' ? {} : { emptyReturnKm }),
    });
  },
} satisfies AreaRunners;
