import { nfseDps } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'nfseDps.isValidId': (i) => nfseDps.isValidId(i.value),
  'nfseDps.parseId': (i) => nfseDps.parseId(i.value),
  'nfseDps.buildId': ({ record }) =>
    nfseDps.buildId({
      municipalityCode: record.municipalityCode ?? '',
      inscType: record.inscType ?? '',
      insc: record.insc ?? '',
      series: record.series ?? '',
      number: record.number ?? '',
    }),
} satisfies AreaRunners;
