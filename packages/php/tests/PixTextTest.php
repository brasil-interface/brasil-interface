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

/** A field that is not valid UTF-8 is not text (C-NORM-1): each builder refuses it and names it, when the other fields are right. */
final class PixTextTest extends TestCase
{
    /** @return iterable<string, array{\Closure(string): string, string, string}> */
    public static function fields(): iterable
    {
        $immediate = [
            'receiver' => 'cobranca@example.com',
            'amount' => '37.00',
            'payerTaxId' => '12345678000195',
            'payerName' => 'Empresa de Serviços SA',
            'expiration' => '3600',
            'message' => 'Serviço realizado.',
        ];
        foreach (\array_keys($immediate) as $field) {
            yield "immediate {$field}" => [static fn(string $bad): string => PixCharge::buildImmediate(new ImmediateChargeInput(...[...$immediate, $field => $bad])), $field, 'pixCharge.R3'];
        }
        $due = [
            'receiver' => 'cobranca@example.com',
            'amount' => '123.45',
            'dueDate' => '2020-12-31',
            'payerTaxId' => '11222333000181',
            'payerName' => 'Empresa de Alimentos SA',
            'validityDays' => '30',
            'fineType' => '2',
            'fineValue' => '15.00',
            'interestType' => '2',
            'interestValue' => '2.00',
            'rebateType' => '1',
            'rebateValue' => '123.44',
            'discountType' => '1',
            'discountValue' => '30.00',
            'discountDate' => '2020-11-30',
            'message' => 'Cobrança dos serviços prestados.',
        ];
        foreach (\array_keys($due) as $field) {
            yield "due {$field}" => [static fn(string $bad): string => PixCharge::buildDue(new DueChargeInput(...[...$due, $field => $bad])), $field, 'pixCharge.R3'];
        }
        $recurrence = [
            'contract' => '63100862',
            'payerTaxId' => '12345678909',
            'payerName' => 'Fulano de Tal',
            'startDate' => '2024-04-01',
            'frequency' => 'MENSAL',
            'retryPolicy' => 'NAO_PERMITE',
            'endDate' => '2025-04-01',
            'description' => 'Serviço de Streamming de Música.',
            'amount' => '35.00',
            'minimumAmount' => null,
            'location' => '108',
            'txid' => '33beb661beda44a8928fef47dbeb2dc5',
        ];
        foreach (\array_keys($recurrence) as $field) {
            yield "recurrence {$field}" => [static fn(string $bad): string => PixAutomatic::buildRecurrence(new RecurrenceInput(...[...$recurrence, $field => $bad])), $field, 'pixAutomatic.R3'];
        }
        $confirmation = [
            'recurrenceId' => 'RN123456782024011577825445612',
            'expiresAt' => '2023-12-20T12:17:11.926Z',
            'payerTaxId' => '12345678909',
            'ispb' => '91193552',
            'account' => '550689',
            'branch' => '2569',
        ];
        foreach (\array_keys($confirmation) as $field) {
            yield "confirmation {$field}" => [static fn(string $bad): string => PixAutomatic::buildConfirmation(new ConfirmationInput(...[...$confirmation, $field => $bad])), $field, 'pixAutomatic.R3'];
        }
        $charge = [
            'recurrenceId' => 'RR1234567820240115abcdefghijk',
            'amount' => '106.07',
            'dueDate' => '2024-04-15',
            'account' => '012682',
            'accountType' => 'CORRENTE',
            'branch' => '9708',
            'adjustToBusinessDay' => 'true',
            'message' => 'Serviços de Streamming de Música e Filmes.',
        ];
        foreach (\array_keys($charge) as $field) {
            yield "charge {$field}" => [static fn(string $bad): string => PixAutomatic::buildCharge(new RecurringChargeInput(...[...$charge, $field => $bad])), $field, 'pixAutomatic.R3'];
        }
        $refund = [
            'amount' => '7.89',
            'nature' => 'RETIRADA',
            'description' => 'Troco "devolvido"',
        ];
        foreach (\array_keys($refund) as $field) {
            yield "refund {$field}" => [static fn(string $bad): string => PixPayment::buildRefund(new RefundInput(...[...$refund, $field => $bad])), $field, 'pixPayment.R1'];
        }
    }

    /** @param \Closure(string): string $build */
    #[DataProvider('fields')]
    public function testAFieldThatIsNotUtf8IsRefusedByName(\Closure $build, string $field, string $rule): void
    {
        try {
            $build("\xFF");
            self::fail('no error');
        } catch (BrasilInterfaceException $e) {
            self::assertSame([ErrorKind::InvalidArgument, $field, $rule], [$e->kind, $e->field, $e->rule]);
        }
    }
}
