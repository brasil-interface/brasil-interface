import type { PresetChip } from '../runner-presets';

const id = 'RR1234567820260715abcdefghijk';
const recs = JSON.stringify({
  recs: [
    {
      idRec: id,
      status: 'REJEITADA',
      encerramento: { rejeicao: { codigo: 'AP13', descricao: 'Rejeitada pelo pagador' } },
    },
  ],
});
const cobsr = JSON.stringify({
  cobsr: [{ idRec: id, txid: '3136957d93134f2184b369e8f1c0729d', status: 'ATIVA', valor: { original: '35.00' } }],
});

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'pixAutomatic.isValidRecurrenceId': [
    { label: id, patch: { value: id } },
    { label: 'RR123', patch: { value: 'RR123' } },
  ],
  'pixAutomatic.getRecurrenceInfo': [{ label: id, patch: { value: id } }],
  'pixAutomatic.buildRecurrence': [
    {
      label: 'MENSAL',
      patch: {
        record: {
          contract: '63100862',
          payerTaxId: '123.456.789-09',
          payerName: 'Fulano de Tal',
          startDate: '2026-08-10',
          frequency: 'MENSAL',
          retryPolicy: 'NAO_PERMITE',
          endDate: '',
          description: 'Academia',
          amount: '35.00',
          minimumAmount: '',
          location: '',
          txid: '',
        },
      },
    },
  ],
  'pixAutomatic.buildConfirmation': [
    {
      label: id,
      patch: {
        record: {
          recurrenceId: id,
          expiresAt: '2026-07-31T23:59:59-03:00',
          payerTaxId: '123.456.789-09',
          ispb: '12345678',
          account: '550689',
          branch: '2569',
        },
      },
    },
  ],
  'pixAutomatic.buildCharge': [
    {
      label: 'R$ 35,00',
      patch: {
        record: {
          recurrenceId: id,
          amount: '35.00',
          dueDate: '2026-08-10',
          account: '012682',
          accountType: 'CORRENTE',
          branch: '9708',
          adjustToBusinessDay: 'true',
          message: 'Academia',
        },
      },
    },
  ],
  'pixAutomatic.getRecurrences': [{ label: 'recs', patch: { value: recs } }],
  'pixAutomatic.getCharges': [{ label: 'cobsr', patch: { value: cobsr } }],
});
