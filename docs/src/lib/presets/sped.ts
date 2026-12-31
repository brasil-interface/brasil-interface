import type { PresetChip } from '../runner-presets';

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'sped.checkStructure': [
    {
      label: 'Minimal valid SPED',
      patch: {
        value:
          '|0000|018|0|01062026|30062026|EMPRESA EXEMPLO|\n|9900|0000|1|\n|9900|9900|4|\n|9900|9990|1|\n|9900|9999|1|\n|9990|6|\n|9999|7|\n',
      },
    },
  ],
});
