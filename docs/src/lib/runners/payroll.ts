import { payroll } from '@brasil-interface/core';
import type { AreaRunners } from '../runner';

export const noInput: string[] = [];

export default {
  'payroll.calculateInss': (i) => payroll.calculateInss(JSON.parse(i.value) as payroll.InssInput),
  'payroll.calculateIrpf': (i) => payroll.calculateIrpf(JSON.parse(i.value) as payroll.IrpfInput),
  'payroll.calculateFgts': (i) => payroll.calculateFgts(JSON.parse(i.value) as payroll.FgtsInput),
  'payroll.calculateSalary': (i) => payroll.calculateSalary(JSON.parse(i.value) as payroll.SalaryInput),
} satisfies AreaRunners;
