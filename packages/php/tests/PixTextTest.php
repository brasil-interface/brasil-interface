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

/** A field that is not valid UTF-8 is not text (C-NORM-1): each builder refuses it before it reads any other field. */
final class PixTextTest extends TestCase
{
    /** @return iterable<string, array{\Closure(string): string, string, string}> */
    public static function fields(): iterable
    {
        $immediate = ['receiver' => '', 'amount' => '', 'payerTaxId' => '', 'payerName' => '', 'expiration' => '', 'message' => ''];
        foreach (\array_keys($immediate) as $field) {
            yield "immediate {$field}" => [static fn(string $bad): string => PixCharge::buildImmediate(new ImmediateChargeInput(...[...$immediate, $field => $bad])), $field, 'pixCharge.R3'];
        }
        $due = [
            'receiver' => '', 'amount' => '', 'dueDate' => '', 'payerTaxId' => '', 'payerName' => '', 'validityDays' => '', 'fineType' => '',
            'fineValue' => '', 'interestType' => '', 'interestValue' => '', 'rebateType' => '', 'rebateValue' => '', 'discountType' => '',
            'discountValue' => '', 'discountDate' => '', 'message' => '',
        ];
        foreach (\array_keys($due) as $field) {
            yield "due {$field}" => [static fn(string $bad): string => PixCharge::buildDue(new DueChargeInput(...[...$due, $field => $bad])), $field, 'pixCharge.R3'];
        }
        $recurrence = [
            'contract' => '', 'payerTaxId' => '', 'payerName' => '', 'startDate' => '', 'frequency' => '', 'retryPolicy' => '', 'endDate' => '',
            'description' => '', 'amount' => '', 'minimumAmount' => '', 'location' => '', 'txid' => '',
        ];
        foreach (\array_keys($recurrence) as $field) {
            yield "recurrence {$field}" => [static fn(string $bad): string => PixAutomatic::buildRecurrence(new RecurrenceInput(...[...$recurrence, $field => $bad])), $field, 'pixAutomatic.R3'];
        }
        $confirmation = ['recurrenceId' => '', 'expiresAt' => '', 'payerTaxId' => '', 'ispb' => '', 'account' => '', 'branch' => ''];
        foreach (\array_keys($confirmation) as $field) {
            yield "confirmation {$field}" => [static fn(string $bad): string => PixAutomatic::buildConfirmation(new ConfirmationInput(...[...$confirmation, $field => $bad])), $field, 'pixAutomatic.R3'];
        }
        $charge = [
            'recurrenceId' => '', 'amount' => '', 'dueDate' => '', 'account' => '', 'accountType' => '', 'branch' => '', 'adjustToBusinessDay' => '',
            'message' => '',
        ];
        foreach (\array_keys($charge) as $field) {
            yield "charge {$field}" => [static fn(string $bad): string => PixAutomatic::buildCharge(new RecurringChargeInput(...[...$charge, $field => $bad])), $field, 'pixAutomatic.R3'];
        }
        $refund = ['amount' => '', 'nature' => '', 'description' => ''];
        foreach (\array_keys($refund) as $field) {
            yield "refund {$field}" => [static fn(string $bad): string => PixPayment::buildRefund(new RefundInput(...[...$refund, $field => $bad])), $field, 'pixPayment.R1'];
        }
    }

    /** @param \Closure(string): string $build */
    #[DataProvider('fields')]
    public function testAFieldThatIsNotUtf8IsRefusedFirst(\Closure $build, string $field, string $rule): void
    {
        try {
            $build("\xFF");
            self::fail('no error');
        } catch (BrasilInterfaceException $e) {
            self::assertSame([ErrorKind::InvalidArgument, $field, $rule], [$e->kind, $e->field, $e->rule]);
        }
    }
}
