import { isbn } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export default {
  'isbn.isValid': (i) => isbn.isValid(i.value),
  'isbn.format': (i) => isbn.format(i.value),
  'isbn.parse': (i) => isbn.parse(i.value),
  'isbn.getInfo': (i) => isbn.getInfo(i.value),
} satisfies AreaRunners;
