import type { PresetChip } from '../runner-presets';

function chip(label: string, fields: Record<string, string>): PresetChip {
  const trip = { date: '2026-10-15', table: 'A', cargo: 'granel_solido', axles: '7', distanceKm: '300', emptyReturnKm: '' };
  return { label, patch: { record: { ...trip, ...fields } } };
}

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'freight.calculate': [
    chip('A, 7, 300 km', {}),
    chip('C, 9, 123.4 km', { table: 'C', cargo: 'frigorificada_ou_aquecida', axles: '9', distanceKm: '123.4' }),
    chip('A, 5, 180 + 180 km', { cargo: 'conteinerizada', axles: '5', distanceKm: '180', emptyReturnKm: '180' }),
  ],
});
