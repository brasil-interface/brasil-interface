import type { PresetChip } from '../runner-presets';

const pix = JSON.stringify({
  pix: [
    {
      endToEndId: 'E12345678202607311221abcdef12345',
      txid: 'fc9a4366ff3d4964b5dbc6c91a8722d3',
      valor: '110.00',
      horario: '2026-07-31T20:15:00.358Z',
      infoPagador: 'Pedido 123',
      devolucoes: [
        {
          id: '123ABC',
          rtrId: 'D12345678202607311221abcdef12345',
          valor: '10.00',
          horario: { solicitacao: '2026-07-31T20:20:00.358Z' },
          status: 'EM_PROCESSAMENTO',
        },
      ],
    },
  ],
});
const cobs = JSON.stringify({
  cobs: [
    {
      txid: '7978c0c97ea847e78e8849634473c1f1',
      status: 'CONCLUIDA',
      valor: { original: '37.00' },
    },
  ],
});

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'pixPayment.buildRefund': [
    { label: 'R$ 7,89', patch: { record: { amount: '7.89', nature: 'ORIGINAL', description: 'Produto em falta' } } },
  ],
  'pixPayment.getPayments': [{ label: 'pix', patch: { value: pix } }],
  'pixPayment.getRefunds': [{ label: 'pix', patch: { value: pix } }],
  'pixPayment.getCharges': [{ label: 'cobs', patch: { value: cobs } }],
});
