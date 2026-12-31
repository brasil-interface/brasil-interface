<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\Generated\TerminationRegistry;
use BrasilInterface\Termination;
use BrasilInterface\TerminationInput;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

final class TerminationTest extends TestCase
{
    public function testDismissalWithoutCauseWithIndemnifiedNotice(): void
    {
        $res = Termination::calculate(new TerminationInput(
            grossSalary: '3000.00',
            admissionDate: '2024-01-15',
            terminationDate: '2026-06-15',
            terminationType: 'dismissal_without_cause',
            noticeMode: 'indemnified',
            fgtsBalance: '7200.00',
        ));

        self::assertSame(
            [
                'salaryBalance' => '1500.00',
                'noticeDays' => 36,
                'noticePay' => '3600.00',
                'thirteenthProportional' => '1750.00',
                'proportionalVacation' => '1500.00',
                'proportionalVacationThird' => '500.00',
                'expiredVacation' => '0.00',
                'expiredVacationThird' => '0.00',
                'totalGross' => '8850.00',
                'fgtsFine' => '2880.00',
            ],
            get_object_vars($res),
        );
    }

    public function testMutualAgreementWithIndemnifiedNotice(): void
    {
        $res = Termination::calculate(new TerminationInput(
            grossSalary: '3000.00',
            admissionDate: '2024-01-15',
            terminationDate: '2026-06-15',
            terminationType: 'mutual_agreement',
            noticeMode: 'indemnified',
            fgtsBalance: '7200.00',
        ));

        self::assertSame('1800.00', $res->noticePay);
        self::assertSame('1440.00', $res->fgtsFine);
        self::assertSame('7050.00', $res->totalGross);
    }

    public function testResignationWorkedNotice(): void
    {
        $res = Termination::calculate(new TerminationInput(
            grossSalary: '3000.00',
            admissionDate: '2024-01-15',
            terminationDate: '2026-06-15',
            terminationType: 'resignation',
            noticeMode: 'worked',
            fgtsBalance: '7200.00',
        ));

        self::assertSame('1500.00', $res->salaryBalance);
        self::assertSame(30, $res->noticeDays);
        self::assertSame('0.00', $res->noticePay);
        self::assertSame('1500.00', $res->thirteenthProportional);
        self::assertSame('1250.00', $res->proportionalVacation);
        self::assertSame('416.67', $res->proportionalVacationThird);
        self::assertSame('4666.67', $res->totalGross);
        self::assertSame('0.00', $res->fgtsFine);
    }

    public function testDismissalForCauseWaivedNotice(): void
    {
        $res = Termination::calculate(new TerminationInput(
            grossSalary: '3000.00',
            admissionDate: '2024-01-15',
            terminationDate: '2026-06-15',
            terminationType: 'dismissal_for_cause',
            noticeMode: 'waived',
            fgtsBalance: '7200.00',
        ));

        self::assertSame('1500.00', $res->salaryBalance);
        self::assertSame(0, $res->noticeDays);
        self::assertSame('0.00', $res->noticePay);
        self::assertSame('0.00', $res->thirteenthProportional);
        self::assertSame('0.00', $res->proportionalVacation);
        self::assertSame('0.00', $res->proportionalVacationThird);
        self::assertSame('1500.00', $res->totalGross);
        self::assertSame('0.00', $res->fgtsFine);
    }

    public function testExpiredVacationOptionalFieldsLeapYearAndCap(): void
    {
        $res = Termination::calculate(new TerminationInput(
            grossSalary: '3000',
            admissionDate: '2000-02-29',
            terminationDate: '2025-02-10',
            terminationType: 'dismissal_without_cause',
            noticeMode: 'worked',
            expiredVacationPeriods: 2,
        ));

        self::assertSame(90, $res->noticeDays);
        self::assertSame('6000.00', $res->expiredVacation);
        self::assertSame('2000.00', $res->expiredVacationThird);
        self::assertSame('0.00', $res->fgtsFine);

        $clamped = Termination::calculate(new TerminationInput(
            grossSalary: '1200.00',
            admissionDate: '2024-02-29',
            terminationDate: '2025-03-10',
            terminationType: 'resignation',
            noticeMode: 'worked',
        ));
        self::assertSame('0.00', $clamped->proportionalVacation);
    }

    public function testSameYearAdmissionShortMonthsAndFebruaryNonLeap(): void
    {
        $res = Termination::calculate(new TerminationInput(
            grossSalary: '3000.5',
            admissionDate: '2025-01-20',
            terminationDate: '2025-03-31',
            terminationType: 'dismissal_without_cause',
            noticeMode: 'worked',
        ));

        self::assertSame('3000.50', $res->salaryBalance);
        self::assertSame(30, $res->noticeDays);
        self::assertSame('500.08', $res->thirteenthProportional);
        self::assertSame('500.08', $res->proportionalVacation);
    }

    public function testFebruaryInLeapYearAndVacationRollover(): void
    {
        $res = Termination::calculate(new TerminationInput(
            grossSalary: '1200.00',
            admissionDate: '2024-01-10',
            terminationDate: '2024-04-05',
            terminationType: 'resignation',
            noticeMode: 'waived',
        ));

        self::assertSame('200.00', $res->salaryBalance);
        self::assertSame('300.00', $res->thirteenthProportional);
        self::assertSame('300.00', $res->proportionalVacation);
        self::assertSame('100.00', $res->proportionalVacationThird);
    }

    public function testYear1900NotLeapAndSameMonthBoundary(): void
    {
        $res = Termination::calculate(new TerminationInput(
            grossSalary: '1200.00',
            admissionDate: '1900-02-01',
            terminationDate: '1900-03-10',
            terminationType: 'resignation',
            noticeMode: 'worked',
        ));

        self::assertSame('100.00', $res->thirteenthProportional);
        self::assertSame('100.00', $res->proportionalVacation);
    }

    public function testProportionalVacationUsesInclusiveFifteenDayThreshold(): void
    {
        $res = Termination::calculate(new TerminationInput(
            grossSalary: '1200.00',
            admissionDate: '2025-01-01',
            terminationDate: '2025-03-15',
            terminationType: 'resignation',
            noticeMode: 'worked',
        ));

        self::assertSame('600.00', $res->salaryBalance);
        self::assertSame('300.00', $res->thirteenthProportional);
        self::assertSame('300.00', $res->proportionalVacation);
    }

    public function testSameMonthAdmissionAndTerminationUsesInclusiveDaysWorked(): void
    {
        $res = Termination::calculate(new TerminationInput(
            grossSalary: '3000.00',
            admissionDate: '2025-05-10',
            terminationDate: '2025-05-20',
            terminationType: 'resignation',
            noticeMode: 'worked',
        ));
        self::assertSame('1100.00', $res->salaryBalance);

        $full = Termination::calculate(new TerminationInput(
            grossSalary: '3000.00',
            admissionDate: '2025-05-01',
            terminationDate: '2025-05-31',
            terminationType: 'resignation',
            noticeMode: 'worked',
        ));
        self::assertSame('3000.00', $full->salaryBalance);

        $partialEnd = Termination::calculate(new TerminationInput(
            grossSalary: '3000.00',
            admissionDate: '2025-05-10',
            terminationDate: '2025-05-31',
            terminationType: 'resignation',
            noticeMode: 'worked',
        ));
        self::assertSame('2200.00', $partialEnd->salaryBalance);
    }

    public function testRegistryRejectsNonObjectAndUnknownField(): void
    {
        $call = TerminationRegistry::calls()['termination.calculate'];

        try {
            $call(['not-an-object'], []);
            self::fail('expected non-object failure');
        } catch (BrasilInterfaceException $e) {
            self::assertSame(ErrorKind::InvalidArgument, $e->kind);
        }

        try {
            $call([(object) ['unknown' => 1]], []);
            self::fail('expected unknown field failure');
        } catch (BrasilInterfaceException $e) {
            self::assertSame(ErrorKind::InvalidArgument, $e->kind);
        }
    }

    public function testFullFebruaryPaysThirtyThirtieths(): void
    {
        $nonLeap = Termination::calculate(new TerminationInput(
            grossSalary: '3000.00',
            admissionDate: '2024-01-10',
            terminationDate: '2025-02-28',
            terminationType: 'resignation',
            noticeMode: 'worked',
        ));
        self::assertSame('3000.00', $nonLeap->salaryBalance);

        $leap = Termination::calculate(new TerminationInput(
            grossSalary: '3000.00',
            admissionDate: '2024-02-01',
            terminationDate: '2024-02-29',
            terminationType: 'resignation',
            noticeMode: 'worked',
        ));
        self::assertSame('3000.00', $leap->salaryBalance);
    }

    public function testCrossYearNoticeProjectionCountsThirteenthAcrossBothYears(): void
    {
        $res = Termination::calculate(new TerminationInput(
            grossSalary: '1200.00',
            admissionDate: '2025-06-01',
            terminationDate: '2025-12-20',
            terminationType: 'dismissal_without_cause',
            noticeMode: 'indemnified',
        ));

        self::assertSame(30, $res->noticeDays);
        self::assertSame('1200.00', $res->noticePay);
        self::assertSame('800.00', $res->thirteenthProportional);
        self::assertSame('800.00', $res->proportionalVacation);
    }

    public function testNoticeProjectionCrossingAnniversaryAddsTwelveVacationMonths(): void
    {
        $res = Termination::calculate(new TerminationInput(
            grossSalary: '1200.00',
            admissionDate: '2024-01-10',
            terminationDate: '2025-12-25',
            terminationType: 'dismissal_without_cause',
            noticeMode: 'indemnified',
        ));

        self::assertSame(33, $res->noticeDays);
        self::assertSame('1300.00', $res->thirteenthProportional);
        self::assertSame('1300.00', $res->proportionalVacation);
    }

    /** @return iterable<string, array{TerminationInput, string, string}> */
    public static function invalidInputs(): iterable
    {
        yield 'grossSalary invalid' => [
            new TerminationInput('abc', '2024-01-15', '2026-06-15', 'resignation', 'worked'),
            'grossSalary',
            'termination.R1',
        ];
        yield 'admissionDate invalid' => [
            new TerminationInput('3000.00', '2024-02-30', '2026-06-15', 'resignation', 'worked'),
            'admissionDate',
            'termination.R1',
        ];
        yield 'terminationDate invalid' => [
            new TerminationInput('3000.00', '2024-01-15', 'bad-date', 'resignation', 'worked'),
            'terminationDate',
            'termination.R1',
        ];
        yield 'terminationDate before admissionDate' => [
            new TerminationInput('3000.00', '2026-06-15', '2024-01-15', 'resignation', 'worked'),
            'terminationDate',
            'termination.R1',
        ];
        yield 'terminationType invalid' => [
            new TerminationInput('3000.00', '2024-01-15', '2026-06-15', 'unknown', 'worked'),
            'terminationType',
            'termination.R2',
        ];
        yield 'noticeMode invalid' => [
            new TerminationInput('3000.00', '2024-01-15', '2026-06-15', 'resignation', 'unknown'),
            'noticeMode',
            'termination.R2',
        ];
        yield 'expiredVacationPeriods negative' => [
            new TerminationInput('3000.00', '2024-01-15', '2026-06-15', 'resignation', 'worked', -1),
            'expiredVacationPeriods',
            'termination.R1',
        ];
        yield 'fgtsBalance invalid' => [
            new TerminationInput('3000.00', '2024-01-15', '2026-06-15', 'resignation', 'worked', 0, '10.123'),
            'fgtsBalance',
            'termination.R1',
        ];
    }

    #[DataProvider('invalidInputs')]
    public function testInvalidInputsRaiseInvalidArgument(TerminationInput $input, string $field, string $rule): void
    {
        try {
            Termination::calculate($input);
            self::fail('calculate must raise');
        } catch (BrasilInterfaceException $e) {
            self::assertSame(ErrorKind::InvalidArgument, $e->kind);
            self::assertSame('termination.calculate', $e->function);
            self::assertSame($field, $e->field);
            self::assertSame($rule, $e->rule);
        }
    }
}
