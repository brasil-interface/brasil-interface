import { nfseDps } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'nfseDps.isValidId': (i) => nfseDps.isValidId(i.value),
  'nfseDps.parseId': (i) => nfseDps.parseId(i.value),
  'nfseDps.buildId': (i) =>
    nfseDps.buildId(i.municipalityCode, i.inscType, i.insc, i.series, i.number),
} satisfies AreaRunners;
