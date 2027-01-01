<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ConfirmationInput;
use BrasilInterface\DueChargeInput;
use BrasilInterface\ErrorKind;
use BrasilInterface\ImmediateChargeInput;
use BrasilInterface\PixAutomatic;
use BrasilInterface\PixCharge;
use BrasilInterface\PixPayment;
use BrasilInterface\RecurrenceInput;
use BrasilInterface\RecurringChargeInput;
use BrasilInterface\RefundInput;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

/** With more than one wrong field, the error is of the first one in order, also when a later one is not valid UTF-8 (pixCharge.R3). */
final class PixOrderTest extends TestCase
{
    /** @return iterable<string, array{\Closure(string, string): string, string, string, string}> */
    public static function builders(): iterable
    {
        yield 'immediate' => [static fn(string $a, string $b): string => PixCharge::buildImmediate(new ImmediateChargeInput($a, '1.00', message: $b)), 'receiver', 'pixCharge.R4', 'pixCharge.R3'];
        yield 'due' => [static fn(string $a, string $b): string => PixCharge::buildDue(new DueChargeInput('a@example.com', $a, '2026-01-01', '12345678909', 'Ana', message: $b)), 'amount', 'pixCharge.R5', 'pixCharge.R3'];
        yield 'recurrence' => [static fn(string $a, string $b): string => PixAutomatic::buildRecurrence(new RecurrenceInput($a, '12345678909', 'Ana', '2026-01-01', 'MENSAL', 'NAO_PERMITE', txid: $b)), 'contract', 'pixAutomatic.R4', 'pixAutomatic.R3'];
        yield 'confirmation' => [static fn(string $a, string $b): string => PixAutomatic::buildConfirmation(new ConfirmationInput('RN123456782024011577825445612', $a, '12345678909', '91193552', '550689', $b)), 'expiresAt', 'pixAutomatic.R10', 'pixAutomatic.R3'];
        yield 'charge' => [static fn(string $a, string $b): string => PixAutomatic::buildCharge(new RecurringChargeInput('RR1234567820240115abcdefghijk', '1.00', $a, '012682', 'CORRENTE', message: $b)), 'dueDate', 'pixAutomatic.R6', 'pixAutomatic.R3'];
        yield 'refund' => [static fn(string $a, string $b): string => PixPayment::buildRefund(new RefundInput($a, description: $b)), 'amount', 'pixPayment.R2', 'pixPayment.R1'];
    }

    /** @param \Closure(string, string): string $build */
    #[DataProvider('builders')]
    public function testTheFirstWrongFieldIsNamed(\Closure $build, string $first, string $rule, string $shape): void
    {
        $this->assertRefused($first, $rule, static fn(): string => $build('', "\xFF"));
        $this->assertRefused($first, $shape, static fn(): string => $build("\xFF", ''));
    }

    public function testAFieldWithoutItsPartnerIsFirstRefusedAsNotText(): void
    {
        $this->assertRefused('payerName', 'pixCharge.R3', static fn(): string => PixCharge::buildImmediate(new ImmediateChargeInput('a@example.com', '1.00', payerName: "\xFF")));
        $this->assertRefused('fineValue', 'pixCharge.R3', static fn(): string => PixCharge::buildDue(new DueChargeInput('a@example.com', '1.00', '2026-01-01', '12345678909', 'Ana', fineValue: "\xFF")));
    }

    /** @param \Closure(): string $call */
    private function assertRefused(string $field, string $rule, \Closure $call): void
    {
        try {
            $call();
            self::fail('no error');
        } catch (BrasilInterfaceException $e) {
            self::assertSame([ErrorKind::InvalidArgument, $field, $rule], [$e->kind, $e->field, $e->rule]);
        }
    }
}
