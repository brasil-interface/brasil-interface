import type { PresetChip } from '../runner-presets';

const charge = {
  receiver: 'cobranca@example.com',
  amount: '37.00',
  payerTaxId: '12.345.678/0001-95',
  payerName: 'Empresa de Serviços SA',
};

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'pixCharge.isValidTxid': [
    { label: 'fc9a4366ff3d4964b5dbc6c91a8722d3', patch: { value: 'fc9a4366ff3d4964b5dbc6c91a8722d3' } },
    { label: 'fc9a4366', patch: { value: 'fc9a4366' } },
  ],
  'pixCharge.buildImmediate': [
    { label: 'R$ 37,00', patch: { record: { ...charge, expiration: '3600', message: 'Serviço realizado.' } } },
  ],
  'pixCharge.buildDue': [
    {
      label: '2026-07-31',
      patch: {
        record: {
          ...charge,
          dueDate: '2026-07-31',
          validityDays: '30',
          fineType: '2',
          fineValue: '2.00',
          interestType: '3',
          interestValue: '1.00',
          rebateType: '',
          rebateValue: '',
          discountType: '1',
          discountValue: '5.00',
          discountDate: '2026-07-20',
          message: 'Serviço realizado.',
        },
      },
    },
  ],
  'pixCharge.getLastPaymentDate': [
    { label: '2020-12-25 + 4', patch: { record: { dueDate: '2020-12-25', validityDays: '4', closedDays: '', uf: '' } } },
    { label: '2026-07-09 + 0 (SP)', patch: { record: { dueDate: '2026-07-09', validityDays: '0', closedDays: '', uf: 'SP' } } },
  ],
});
