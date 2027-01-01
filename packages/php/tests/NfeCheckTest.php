<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\NfeCheck;
use BrasilInterface\NfeCheckInput;
use BrasilInterface\NfeCheckItemInput;
use PHPUnit\Framework\TestCase;

final class NfeCheckTest extends TestCase
{
    private const VALID_KEY = '35260747300005000101550010000000011000000013';
    private const VALID_CNPJ = '47.300.005/0001-01';
    private const OTHER_CNPJ = '11.222.333/0001-81';
    private const VALID_CPF = '52998224725';

    public function testExpectedTotalFollowsW16Formula(): void
    {
        self::assertSame(11000, NfeCheck::expectedTotal(10000, 500, 200, 1700));
        self::assertSame(0, NfeCheck::expectedTotal(0, 0, 0, 0));
    }

    public function testExpectedTotalRejectsNegativeAndNonIntegerAmounts(): void
    {
        foreach ([
            [-1, 0, 0, 0],
            [0, -1, 0, 0],
            [0, 0, -1, 0],
            [0, 0, 0, -1],
            [1.5, 0, 0, 0],
        ] as $args) {
            try {
                NfeCheck::expectedTotal($args[0], $args[1], $args[2], $args[3]);
                self::fail('expectedTotal must raise');
            } catch (BrasilInterfaceException $e) {
                self::assertSame(ErrorKind::InvalidInput, $e->kind);
                self::assertSame('nfeCheck.expectedTotal', $e->function);
                self::assertSame('nfeCheck.R1', $e->rule);
                self::assertNull($e->field);
            }
        }
    }

    public function testCheckReturnsEmptyListForValidFields(): void
    {
        self::assertSame([], NfeCheck::check(new NfeCheckInput(self::VALID_KEY, self::VALID_CNPJ, '', 10000, 500, 0, 500, 10000)));
        self::assertSame([], NfeCheck::check(new NfeCheckInput(self::VALID_KEY, self::VALID_CNPJ, '   ', 10000, 0, 0, 0, 10000)));
        self::assertSame([], NfeCheck::check(new NfeCheckInput(self::VALID_KEY, self::VALID_CNPJ, self::VALID_CPF, 10000, 0, 0, 0, 10000)));
        self::assertSame([], NfeCheck::check(new NfeCheckInput(self::VALID_KEY, self::VALID_CNPJ, self::OTHER_CNPJ, 10000, 0, 0, 0, 10000)));
    }

    public function testCheckReportsIssuesInFixedOrder(): void
    {
        self::assertSame(
            ['invalid_access_key', 'invalid_issuer_cnpj', 'invalid_recipient_document', 'total_mismatch'],
            NfeCheck::check(new NfeCheckInput(
                '35260747300005000101550010000000011000000014',
                '47300005000102',
                '123',
                10000,
                0,
                0,
                0,
                9999,
            )),
        );
        self::assertSame(
            ['issuer_key_mismatch'],
            NfeCheck::check(new NfeCheckInput(self::VALID_KEY, self::OTHER_CNPJ, '', 10000, 0, 0, 0, 10000)),
        );
        self::assertSame(
            ['negative_amount'],
            NfeCheck::check(new NfeCheckInput(self::VALID_KEY, '47300005000101', '', -100, 0, 0, 0, -100)),
        );
        self::assertSame(
            ['negative_amount'],
            NfeCheck::check(new NfeCheckInput(self::VALID_KEY, '47300005000101', '', 100, 0, 0, 0, -1)),
        );
    }

    public function testCheckItemReturnsEmptyListForValidFields(): void
    {
        self::assertSame([], NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '2.5', '10.00', 2500)));
        self::assertSame([], NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '101', '3', '0.3333', 100)));
        self::assertSame([], NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '102', '0', '10.00', 0)));
        self::assertSame([], NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '2', '10.00', 2001)));
        self::assertSame([], NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '2', '10.00', 1999)));
        self::assertSame([], NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', " \u{00A0}2.5\t", '10.00', 2500)));
        // HALF_EVEN tie checks: 0.5 -> 0 (even), 1.5 -> 2 (even), 2.5 -> 2 (even), 0.50000001 -> 1.
        self::assertSame([], NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '1', '0.005', 0)));
        self::assertSame([], NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '1', '0.015', 2)));
        self::assertSame([], NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '1', '0.025', 2)));
        self::assertSame([], NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '1', '0.0050000001', 1)));
    }

    public function testARecipientThatIsNotValidUtf8IsNotEmpty(): void
    {
        self::assertSame(
            ['invalid_recipient_document'],
            NfeCheck::check(new NfeCheckInput('35260747300005000101550010000000011000000013', '47.300.005/0001-01', "\xFF", 10000, 0, 0, 0, 10000)),
        );
    }

    public function testCheckItemReportsIssuesInFixedOrder(): void
    {
        self::assertSame(
            ['invalid_ncm', 'invalid_cfop', 'invalid_tax_situation', 'item_total_mismatch'],
            NfeCheck::checkItem(new NfeCheckItemInput('00000000', '9999', '99', '2', '10.00', 2500)),
        );
        self::assertSame(
            ['item_total_mismatch'],
            NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '2', '10.00', 2002)),
        );
        self::assertSame(
            ['item_total_mismatch'],
            NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '2', '10.00', 1998)),
        );
        self::assertSame(
            ['item_total_mismatch'],
            NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '99999999999.9999', '99999999999.9999999999', \PHP_INT_MAX)),
        );
        self::assertSame(
            ['item_total_mismatch'],
            NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '0', '10.00', 2)),
        );
        self::assertSame(
            ['invalid_amount'],
            NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '-1', '10.00', 1000)),
        );
        self::assertSame(
            ['invalid_amount'],
            NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '2', '-10.00', 2000)),
        );
        self::assertSame(
            ['invalid_amount'],
            NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '2', '10.00', -1)),
        );
        self::assertSame(
            ['invalid_amount'],
            NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '123456789012', '1', 0)),
        );
        self::assertSame(
            ['invalid_amount'],
            NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '1.12345', '1', 0)),
        );
        self::assertSame(
            ['invalid_amount'],
            NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '1', '1.12345678901', 0)),
        );
        self::assertSame(
            ['invalid_amount'],
            NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', '1,5', '10.00', 1500)),
        );
        self::assertSame(
            ['invalid_amount'],
            NfeCheck::checkItem(new NfeCheckItemInput('01012100', '5102', '000', "\xFF", '10.00', 0)),
        );
    }

    public function testRegistryRejectsBadInput(): void
    {
        $calls = \BrasilInterface\Generated\NfeCheckRegistry::calls();
        foreach (['nfeCheck.check', 'nfeCheck.checkItem'] as $fn) {
            foreach (['bad', (object) ['extra' => 1]] as $arg) {
                try {
                    $calls[$fn]([$arg], []);
                    self::fail('expected BrasilInterfaceException');
                } catch (BrasilInterfaceException $e) {
                    self::assertSame(ErrorKind::InvalidArgument, $e->kind);
                }
            }
        }
        try {
            $calls['nfeCheck.check']([(object) ['accessKey' => 'a', 'issuerCnpj' => 'b', 'recipientDocument' => '', 'productsTotalCents' => 'x']], []);
            self::fail('expected BrasilInterfaceException');
        } catch (BrasilInterfaceException $e) {
            self::assertSame(ErrorKind::InvalidArgument, $e->kind);
        }
    }
}
