<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\FgtsInput;
use BrasilInterface\Generated\PayrollRegistry;
use BrasilInterface\InssInput;
use BrasilInterface\IrpfInput;
use BrasilInterface\Payroll;
use BrasilInterface\SalaryInput;
use PHPUnit\Framework\TestCase;

final class PayrollTest extends TestCase
{
    public function testCalculateInssMatchesSpecCases(): void
    {
        $zero = Payroll::calculateInss(new InssInput(grossSalary: '0.00', month: '2026-06'));
        self::assertSame('0.00', $zero->contribution);
        self::assertSame('0.00', $zero->contributionBase);
        self::assertSame('8475.55', $zero->ceiling);
        self::assertSame('0.00', $zero->effectiveRate);
        self::assertSame('Portaria Interministerial MPS/MF nº 13/2026', $zero->act);

        $first = Payroll::calculateInss(new InssInput(grossSalary: '1621.00', month: '2026-01'));
        self::assertSame('121.57', $first->contribution);
        self::assertSame('1621.00', $first->contributionBase);
        self::assertSame('7.50', $first->effectiveRate);

        $mid = Payroll::calculateInss(new InssInput(grossSalary: '6000.00', month: '2026-06'));
        self::assertSame('641.50', $mid->contribution);
        self::assertSame('6000.00', $mid->contributionBase);
        self::assertSame('10.69', $mid->effectiveRate);

        $capped = Payroll::calculateInss(new InssInput(grossSalary: '10000.00', month: '2026-12'));
        self::assertSame('988.07', $capped->contribution);
        self::assertSame('8475.55', $capped->contributionBase);
        self::assertSame('9.88', $capped->effectiveRate);
    }

    public function testCalculateInssValidatesInputsAndRange(): void
    {
        $this->expectError(
            ErrorKind::OutOfRange,
            'payroll.R3',
            null,
            static fn() => Payroll::calculateInss(new InssInput(grossSalary: '5000.00', month: '2027-01')),
        );
        $this->expectError(
            ErrorKind::OutOfRange,
            'payroll.R3',
            null,
            static fn() => Payroll::calculateInss(new InssInput(grossSalary: '5000.00', month: '2025-12')),
        );
        $this->expectError(
            ErrorKind::InvalidArgument,
            'payroll.R2',
            'month',
            static fn() => Payroll::calculateInss(new InssInput(grossSalary: '5000.00', month: '2026-13')),
        );
        $this->expectError(
            ErrorKind::InvalidArgument,
            'payroll.R2',
            'month',
            static fn() => Payroll::calculateInss(new InssInput(grossSalary: '5000.00', month: "2026-06\n")),
        );
        $this->expectError(
            ErrorKind::InvalidArgument,
            'payroll.R1',
            'grossSalary',
            static fn() => Payroll::calculateInss(new InssInput(grossSalary: '-1.00', month: '2026-06')),
        );
        $this->expectError(
            ErrorKind::InvalidArgument,
            'payroll.R1',
            'grossSalary',
            static fn() => Payroll::calculateInss(new InssInput(grossSalary: '10.123', month: '2026-06')),
        );
        $this->expectError(
            ErrorKind::InvalidArgument,
            'payroll.R1',
            'grossSalary',
            static fn() => Payroll::calculateInss(new InssInput(grossSalary: '01.00', month: '2026-06')),
        );
    }

    public function testCalculateIrpfMatchesSpecCases(): void
    {
        $five = Payroll::calculateIrpf(new IrpfInput(grossSalary: '5000.00', month: '2026-06'));
        self::assertSame('0.00', $five->tax);
        self::assertSame('312.89', $five->taxBeforeReduction);
        self::assertSame('312.89', $five->reduction);
        self::assertSame('4392.80', $five->taxableBase);
        self::assertSame('607.20', $five->deductionUsed);
        self::assertTrue($five->usedSimplified);
        self::assertSame('Lei nº 15.191/2025; Lei nº 15.270/2025', $five->act);

        $six = Payroll::calculateIrpf(new IrpfInput(grossSalary: '6000.00', month: '2026-06'));
        self::assertSame('385.11', $six->tax);
        self::assertSame('564.86', $six->taxBeforeReduction);
        self::assertSame('179.75', $six->reduction);
        self::assertSame('5358.50', $six->taxableBase);
        self::assertSame('641.50', $six->deductionUsed);
        self::assertFalse($six->usedSimplified);

        $ten = Payroll::calculateIrpf(new IrpfInput(grossSalary: '10000.00', month: '2026-06'));
        self::assertSame('1569.55', $ten->tax);
        self::assertSame('1569.55', $ten->taxBeforeReduction);
        self::assertSame('0.00', $ten->reduction);
        self::assertSame('9011.93', $ten->taxableBase);
        self::assertSame('988.07', $ten->deductionUsed);
        self::assertFalse($ten->usedSimplified);
    }

    public function testCalculateIrpfDeductionsAndEdgeCases(): void
    {
        $withDeductions = Payroll::calculateIrpf(new IrpfInput(
            grossSalary: '6000.00',
            month: '2026-06',
            inss: '641.50',
            dependents: 2,
            alimony: '500.00',
            otherDeductions: '100',
        ));
        // legal deductions = 641.50 + 2 * 189.59 + 500.00 + 100.00 = 1620.68
        self::assertSame('1620.68', $withDeductions->deductionUsed);
        self::assertSame('4379.32', $withDeductions->taxableBase);
        self::assertFalse($withDeductions->usedSimplified);

        $outOfRangeWithExplicitInss = static fn() => Payroll::calculateIrpf(new IrpfInput(
            grossSalary: '6000.00',
            month: '2027-01',
            inss: '641.50',
        ));
        $this->expectError(ErrorKind::OutOfRange, 'payroll.R3', null, $outOfRangeWithExplicitInss);

        $huge = Payroll::calculateIrpf(new IrpfInput(
            grossSalary: '999999999999999.99',
            month: '2026-06',
            inss: '0.00',
        ));
        self::assertSame('999999999999392.79', $huge->taxableBase);
        self::assertSame('274999999998924.29', $huge->tax);

        $this->expectError(
            ErrorKind::InvalidArgument,
            'payroll.R5',
            'dependents',
            static fn() => Payroll::calculateIrpf(new IrpfInput(grossSalary: '5000.00', month: '2026-06', dependents: -1)),
        );

        // The product rounds half-up first: 0.133145 * 7000.00 = 932.015 -> 932.02, and 978.62 - 932.02 = 46.60
        $seven = Payroll::calculateIrpf(new IrpfInput(grossSalary: '7000.00', month: '2026-06'));
        self::assertSame('46.60', $seven->reduction);

        // Huge dependents must not overflow to float
        $manyDeps = Payroll::calculateIrpf(new IrpfInput(
            grossSalary: '6000.00',
            month: '2026-06',
            dependents: \PHP_INT_MAX,
        ));
        self::assertSame('0.00', $manyDeps->tax);
        self::assertSame('0.00', $manyDeps->taxableBase);
        self::assertFalse($manyDeps->usedSimplified);

        // Deductions are validated before table lookup (even when inss is omitted and month is out of range)
        $this->expectError(
            ErrorKind::InvalidArgument,
            'payroll.R5',
            'dependents',
            static fn() => Payroll::calculateIrpf(new IrpfInput(grossSalary: '5000.00', month: '2027-01', dependents: -1)),
        );
        $this->expectError(
            ErrorKind::InvalidArgument,
            'payroll.R1',
            'alimony',
            static fn() => Payroll::calculateIrpf(new IrpfInput(grossSalary: '5000.00', month: '2027-01', alimony: 'bad')),
        );
        $this->expectError(
            ErrorKind::InvalidArgument,
            'payroll.R1',
            'otherDeductions',
            static fn() => Payroll::calculateIrpf(new IrpfInput(grossSalary: '5000.00', month: '2027-01', otherDeductions: '-5')),
        );
    }

    public function testCalculateIrpfZeroAndExactDecimals(): void
    {
        $zero = Payroll::calculateIrpf(new IrpfInput(grossSalary: '0', month: '2026-06'));
        self::assertSame('0.00', $zero->tax);
        self::assertSame('0.00', $zero->taxableBase);
        self::assertTrue($zero->usedSimplified);

        $oneFrac = Payroll::calculateInss(new InssInput(grossSalary: '1000.5', month: '2026-06'));
        self::assertSame('1000.50', $oneFrac->contributionBase);
    }

    public function testCalculateFgtsMatchesSpecCasesAndRejectsUnknownCategory(): void
    {
        $std = Payroll::calculateFgts(new FgtsInput(grossSalary: '6000.00'));
        self::assertSame('480.00', $std->deposit);
        self::assertSame('8.00', $std->rate);
        self::assertSame('Lei nº 8.036/1990, art. 15', $std->act);

        $app = Payroll::calculateFgts(new FgtsInput(grossSalary: '1621.00', category: 'apprentice'));
        self::assertSame('32.42', $app->deposit);
        self::assertSame('2.00', $app->rate);

        $trunc = Payroll::calculateFgts(new FgtsInput(grossSalary: '100.09', category: 'standard'));
        self::assertSame('8.00', $trunc->deposit);

        $this->expectError(
            ErrorKind::InvalidArgument,
            'payroll.R6',
            'category',
            static fn() => Payroll::calculateFgts(new FgtsInput(grossSalary: '1621.00', category: 'unknown')),
        );
    }

    public function testCalculateSalaryMatchesSpecCases(): void
    {
        $res = Payroll::calculateSalary(new SalaryInput(grossSalary: '6000.00', month: '2026-06'));
        self::assertSame('6000.00', $res->grossSalary);
        self::assertSame('641.50', $res->inss);
        self::assertSame('385.11', $res->irpf);
        self::assertSame('4973.39', $res->netSalary);
        self::assertSame('480.00', $res->fgts);

        $app = Payroll::calculateSalary(new SalaryInput(
            grossSalary: '1621.00',
            month: '2026-06',
            fgtsCategory: 'apprentice',
        ));
        self::assertSame('121.57', $app->inss);
        self::assertSame('0.00', $app->irpf);
        self::assertSame('1499.43', $app->netSalary);
        self::assertSame('32.42', $app->fgts);

        // Errors from calculateSalary keep function="payroll.calculateSalary" and field="fgtsCategory"
        $this->expectError(
            ErrorKind::OutOfRange,
            'payroll.R3',
            null,
            static fn() => Payroll::calculateSalary(new SalaryInput(grossSalary: '6000.00', month: '2027-01')),
            'payroll.calculateSalary',
        );
        $this->expectError(
            ErrorKind::InvalidArgument,
            'payroll.R5',
            'dependents',
            static fn() => Payroll::calculateSalary(new SalaryInput(grossSalary: '6000.00', month: '2026-06', dependents: -1)),
            'payroll.calculateSalary',
        );
        $this->expectError(
            ErrorKind::InvalidArgument,
            'payroll.R6',
            'fgtsCategory',
            static fn() => Payroll::calculateSalary(new SalaryInput(grossSalary: '6000.00', month: '2026-06', fgtsCategory: 'unknown')),
            'payroll.calculateSalary',
        );
    }

    public function testRegistryRejectsBadObjectsUnknownFieldsAndNonIntDependents(): void
    {
        $calls = PayrollRegistry::calls();
        foreach (['payroll.calculateInss', 'payroll.calculateIrpf', 'payroll.calculateFgts', 'payroll.calculateSalary'] as $fn) {
            $call = $calls[$fn];
            $this->expectError(ErrorKind::InvalidArgument, 'payroll.R1', 'fields', static fn() => $call(['not-obj'], []));
            $this->expectError(ErrorKind::InvalidArgument, 'C-OPT-1', 'unknown', static fn() => $call([(object) ['unknown' => 1]], []));
        }
        $this->expectError(
            ErrorKind::InvalidArgument,
            'payroll.R1',
            'dependents',
            static fn() => $calls['payroll.calculateIrpf']([(object) ['grossSalary' => '5000.00', 'month' => '2026-06', 'dependents' => 'bad']], []),
        );
    }

    /** @param \Closure(): mixed $call */
    private function expectError(ErrorKind $kind, string $rule, ?string $field, \Closure $call, ?string $function = null): void
    {
        try {
            $call();
            self::fail("expected {$kind->value}");
        } catch (BrasilInterfaceException $e) {
            self::assertSame($kind, $e->kind);
            self::assertSame($rule, $e->rule);
            self::assertSame($field, $e->field);
            if ($function !== null) {
                self::assertSame($function, $e->function);
            }
        }
    }
}
