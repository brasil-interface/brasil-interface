import { areaCode } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'areaCode.getByMunicipalityCode': (i) => areaCode.getByMunicipalityCode(i.value),
  'areaCode.getInfo': (i) => areaCode.getInfo(i.value),
  'areaCode.listByState': (i) => areaCode.listByState(i.value.trim().toUpperCase()),
} satisfies AreaRunners;
