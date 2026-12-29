import { mdfeKey } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'mdfeKey.isValid': (i) => mdfeKey.isValid(i.value),
  'mdfeKey.format': (i) => mdfeKey.format(i.value),
  'mdfeKey.parse': (i) => mdfeKey.parse(i.value),
  'mdfeKey.getInfo': (i) => mdfeKey.getInfo(i.value),
  // The preset names every field, and the core refuses a wrong one.
  'mdfeKey.build': (i) => mdfeKey.build(i.record as unknown as mdfeKey.MdfeKeyInput),
} satisfies AreaRunners;
