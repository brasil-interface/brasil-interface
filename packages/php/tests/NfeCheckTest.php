<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\NfeCheck;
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
        self::assertSame([], NfeCheck::check(self::VALID_KEY, self::VALID_CNPJ, '', 10000, 500, 0, 500, 10000));
        self::assertSame([], NfeCheck::check(self::VALID_KEY, self::VALID_CNPJ, '   ', 10000, 0, 0, 0, 10000));
        self::assertSame([], NfeCheck::check(self::VALID_KEY, self::VALID_CNPJ, self::VALID_CPF, 10000, 0, 0, 0, 10000));
        self::assertSame([], NfeCheck::check(self::VALID_KEY, self::VALID_CNPJ, self::OTHER_CNPJ, 10000, 0, 0, 0, 10000));
    }

    public function testCheckReportsIssuesInFixedOrder(): void
    {
        self::assertSame(
            ['invalid_access_key', 'invalid_issuer_cnpj', 'invalid_recipient_document', 'total_mismatch'],
            NfeCheck::check(
                '35260747300005000101550010000000011000000014',
                '47300005000102',
                '123',
                10000,
                0,
                0,
                0,
                9999,
            ),
        );
        self::assertSame(
            ['issuer_key_mismatch'],
            NfeCheck::check(self::VALID_KEY, self::OTHER_CNPJ, '', 10000, 0, 0, 0, 10000),
        );
        self::assertSame(
            ['negative_amount'],
            NfeCheck::check(self::VALID_KEY, '47300005000101', '', -100, 0, 0, 0, -100),
        );
        self::assertSame(
            ['negative_amount'],
            NfeCheck::check(self::VALID_KEY, '47300005000101', '', 100, 0, 0, 0, -1),
        );
    }

    public function testCheckItemReturnsEmptyListForValidFields(): void
    {
        self::assertSame([], NfeCheck::checkItem('01012100', '5102', '000', 2, 1000, 2000));
        self::assertSame([], NfeCheck::checkItem('01012100', '5102', '102', 0, 1000, 0));
    }

    public function testCheckItemReportsIssuesInFixedOrder(): void
    {
        self::assertSame(
            ['invalid_ncm', 'invalid_cfop', 'invalid_tax_situation', 'item_total_mismatch'],
            NfeCheck::checkItem('00000000', '9999', '99', 2, 1000, 2500),
        );
        self::assertSame(
            ['negative_amount'],
            NfeCheck::checkItem('01012100', '5102', '000', -1, 1000, -1000),
        );
        self::assertSame(
            ['negative_amount'],
            NfeCheck::checkItem('01012100', '5102', '000', 2, -1000, -2000),
        );
        self::assertSame(
            ['negative_amount'],
            NfeCheck::checkItem('01012100', '5102', '000', 2, 1000, -1),
        );
        self::assertSame(
            ['negative_amount'],
            NfeCheck::checkItem('01012100', '5102', '000', 1.5, 1000, 1500),
        );
        self::assertSame(
            ['item_total_mismatch'],
            NfeCheck::checkItem('01012100', '5102', '000', \PHP_INT_MAX, \PHP_INT_MAX, \PHP_INT_MAX),
        );
        self::assertSame(
            ['item_total_mismatch'],
            NfeCheck::checkItem('01012100', '5102', '000', 0, 1000, 1),
        );
    }
}
