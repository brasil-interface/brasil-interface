<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\DueChargeInput;
use BrasilInterface\ErrorKind;
use BrasilInterface\ImmediateChargeInput;
use BrasilInterface\PixCharge;
use PHPUnit\Framework\TestCase;

final class PixChargeTest extends TestCase
{
    private const RECEIVER = 'cobranca@example.com';

    public function testAnImmediateChargeIsJsonThatReadsBack(): void
    {
        $payerName = 'Ana "Naná" \\ Souza';
        $body = PixCharge::buildImmediate(new ImmediateChargeInput(
            receiver: self::RECEIVER,
            amount: '37.00',
            payerTaxId: '11222333000181',
            payerName: $payerName,
        ));

        self::assertSame(
            [
                'calendario' => ['expiracao' => 86400],
                'devedor' => ['cnpj' => '11222333000181', 'nome' => $payerName],
                'valor' => ['original' => '37.00'],
                'chave' => self::RECEIVER,
            ],
            \json_decode($body, true, flags: \JSON_THROW_ON_ERROR),
        );
    }

    public function testADueChargeIsJsonThatReadsBack(): void
    {
        $body = PixCharge::buildDue(new DueChargeInput(
            receiver: self::RECEIVER,
            amount: '37.00',
            dueDate: '2026-07-31',
            payerTaxId: '11222333000181',
            payerName: 'Empresa de Alimentos SA',
            fineType: '2',
            fineValue: '2',
            interestType: '3',
            interestValue: '1',
            discountType: '1',
            discountValue: '5.5',
            discountDate: '2026-07-20',
        ));

        $json = \json_decode($body, true, flags: \JSON_THROW_ON_ERROR);
        self::assertIsArray($json);
        self::assertSame(
            [
                'original' => '37.00',
                'multa' => ['modalidade' => 2, 'valorPerc' => '2.00'],
                'juros' => ['modalidade' => 3, 'valorPerc' => '1.00'],
                'desconto' => ['modalidade' => 1, 'descontoDataFixa' => [['data' => '2026-07-20', 'valorPerc' => '5.50']]],
            ],
            $json['valor'],
        );
    }

    public function testAnErrorNamesTheFieldAndTheRule(): void
    {
        try {
            PixCharge::buildDue(new DueChargeInput(
                receiver: self::RECEIVER,
                amount: '37.00',
                dueDate: '2026-07-31',
                payerTaxId: '11222333000181',
                payerName: 'Empresa de Alimentos SA',
                discountDate: '2026-07-20',
            ));
            self::fail('no error');
        } catch (BrasilInterfaceException $e) {
            self::assertSame(
                [ErrorKind::InvalidArgument, 'pixCharge.buildDue', 'discountDate', 'pixCharge.R15'],
                [$e->kind, $e->function, $e->field, $e->rule],
            );
        }
    }

    public function testTheClosedDaysAreNotChanged(): void
    {
        $closed = ['2026-08-03', '2026-07-31'];

        self::assertSame('2026-08-04', PixCharge::getLastPaymentDate('2026-07-31', 0, $closed));
        self::assertSame(['2026-08-03', '2026-07-31'], $closed);
    }

    public function testTextThatIsNotUtf8IsNotText(): void
    {
        $this->assertRaises(ErrorKind::InvalidArgument, 'pixCharge.R3', fn() => PixCharge::buildDue(new DueChargeInput(
            receiver: self::RECEIVER,
            amount: '37.00',
            dueDate: '2026-07-31',
            payerTaxId: '11222333000181',
            payerName: "\xC3\x28",
        )));
    }

    public function testClosedDaysThatIsNotAListIsRefused(): void
    {
        foreach ([null, '2026-03-02', ['a' => '2026-03-02']] as $closed) {
            $this->assertRaises(ErrorKind::InvalidArgument, 'pixCharge.R17', fn() => PixCharge::getLastPaymentDate('2026-03-02', 1, $closed));
        }
    }

    public function testAHugeCountIsOutOfRangeAtOnce(): void
    {
        foreach ([\PHP_INT_MAX, 1_000_000_000_000_000] as $days) {
            $this->assertRaises(ErrorKind::OutOfRange, 'pixCharge.R19', fn() => PixCharge::getLastPaymentDate('2026-03-02', $days, []));
            $this->assertRaises(ErrorKind::OutOfRange, 'pixCharge.R19', fn() => PixCharge::getLastPaymentDate('1900-01-02', $days, []));
        }
    }

    private function assertRaises(ErrorKind $kind, string $rule, \Closure $call): void
    {
        try {
            $call();
        } catch (BrasilInterfaceException $e) {
            self::assertSame([$kind, $rule], [$e->kind, $e->rule]);

            return;
        }
        self::fail("no error, expected {$rule}");
    }
}
