import type { PresetChip } from '../runner-presets';

const totals = { productsTotalCents: '10000', discountCents: '500', icmsDesonCents: '200', additionsCents: '1700' };
const invoice = {
  accessKey: '35260747300005000101550010000000011000000013',
  issuerCnpj: '47.300.005/0001-01',
  recipientDocument: '',
  ...totals,
};
const item = { ncmCode: '01012100', cfopCode: '5102', taxSituation: '000', quantity: '2', unitPrice: '10.00' };

export default (_c: Record<string, string>): Record<string, PresetChip[]> => ({
  'nfeCheck.expectedTotal': [{ label: 'R$ 110,00', patch: { record: totals } }],
  'nfeCheck.check': [
    { label: 'R$ 110,00', patch: { record: { ...invoice, invoiceTotalCents: '11000' } } },
    { label: 'R$ 109,99', patch: { record: { ...invoice, invoiceTotalCents: '10999' } } },
  ],
  'nfeCheck.checkItem': [
    { label: '2 x R$ 10,00 = R$ 20,00', patch: { record: { ...item, itemTotalCents: '2000' } } },
    { label: '2 x R$ 10,00 = R$ 20,02', patch: { record: { ...item, itemTotalCents: '2002' } } },
  ],
});
