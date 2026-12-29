<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\Rent;
use PHPUnit\Framework\TestCase;

final class RentTest extends TestCase
{
    public function testMultipliesTheMonthlyChangesAndRoundsHalfUp(): void
    {
        $flat = Rent::adjust('1000.00', \array_fill(0, 12, '1'));
        self::assertSame('1126.83', $flat->amount);
        self::assertSame('1.12682503', $flat->factor);
        self::assertSame('1.01', Rent::adjust('1.00', self::months('0.5'))->amount);
        // The exact factor is 1.0036059459...: the ninth place is 5, so the eighth rounds up.
        self::assertSame('1.00360595', Rent::adjust('1000.00', \array_fill(0, 12, '0.03'))->factor);
    }

    public function testLowersTheRentWhenTheIndexFalls(): void
    {
        self::assertSame('900.00', Rent::adjust('1000.00', self::months('-10'))->amount);
        self::assertSame('0.00', Rent::adjust('1000.00', \array_fill(0, 12, '-99.9999999999'))->amount);
    }

    public function testKeepsTheExactProductOfALongPeriod(): void
    {
        $rent = Rent::adjust('1000.00', \array_fill(0, 600, '1'));
        self::assertSame('391583.40', $rent->amount);
        self::assertSame('391.58339700', $rent->factor);
        // The factor of a rent of 0 is still exact: 625 digits before the point, printed from the limbs.
        $zero = Rent::adjust('0.00', \array_fill(0, 600, '999.9999999999'));
        self::assertSame('0.00', $zero->amount);
        self::assertSame(634, \strlen($zero->factor));
        self::assertStringStartsWith('68487465537974332787', $zero->factor);
        self::assertStringEndsWith('56238404', $zero->factor);
    }

    public function testReadsTheAmountWithOrWithoutCentsAndTrimsIt(): void
    {
        self::assertSame('1127.39', Rent::adjust('1000.5', \array_fill(0, 12, '1'))->amount);
        self::assertSame('1000.00', Rent::adjust(" 1000.00\t", self::months('0'))->amount);
        self::assertSame('0.00', Rent::adjust('0', \array_fill(0, 12, '1'))->amount);
    }

    public function testRatesAreExactAndNotTrimmed(): void
    {
        self::assertSame('1000.00', Rent::adjust('1000.00', \array_fill(0, 12, '0.0000000001'))->amount);
        self::assertSame('1.00000000', Rent::adjust('1000.00', \array_fill(0, 12, '-0'))->factor);
    }

    public function testChecksTheChangesThenTheAmountThenTheLimit(): void
    {
        $this->assertRaises(ErrorKind::InvalidArgument, 'rent.R2', fn() => Rent::adjust('x', ['x']));
        $this->assertRaises(ErrorKind::InvalidArgument, 'rent.R3', fn() => Rent::adjust('x', []));
        $this->assertRaises(ErrorKind::InvalidInput, 'rent.R1', fn() => Rent::adjust('x', self::months('0')));
        foreach ([['1000000000000.00', '-50'], ['999999999999.99', '0.01']] as [$amount, $rate]) {
            $this->assertRaises(ErrorKind::OutOfRange, 'rent.R8', fn() => Rent::adjust($amount, self::months($rate)));
        }
    }

    public function testRefusesAChangeListThatIsNotAListOfChanges(): void
    {
        $bad = [
            null,
            '0.52',
            ['a' => '0.00', ...\array_fill(0, 11, '0.00')],
            [1, ...\array_fill(0, 11, '0.00')],
            [null, ...\array_fill(0, 11, '0.00')],
            \array_fill(0, 12, ' 0.52'),
            \array_fill(0, 12, "0.52\n"),
            \array_fill(0, 12, ''),
            \array_fill(0, 12, '1000'),
            \array_fill(0, 12, '-999'),
            \array_fill(0, 12, '-100'),
            \array_fill(0, 12, '0.12345678901'),
            \array_fill(0, 12, '1.'),
            \array_fill(0, 12, '+1'),
        ];
        foreach ($bad as $rates) {
            $this->assertRaises(ErrorKind::InvalidArgument, 'rent.R2', fn() => Rent::adjust('1.00', $rates));
        }
        $this->assertRaises(ErrorKind::InvalidArgument, 'rent.R2', fn() => Rent::adjust('1.00', null));
    }

    public function testRefusesAChangeListOfTheWrongLength(): void
    {
        $this->assertRaises(ErrorKind::InvalidArgument, 'rent.R3', fn() => Rent::adjust('1.00', \array_fill(0, 11, '0')));
        $this->assertRaises(ErrorKind::InvalidArgument, 'rent.R3', fn() => Rent::adjust('1.00', \array_fill(0, 601, '0')));
    }

    public function testRefusesAnAmountThatIsNotLikeCurrencyFormat(): void
    {
        foreach (['1000.005', '1,00', '-1.00', '1e3', "1 000.00", "\xff", \str_repeat('1', 257)] as $amount) {
            $this->assertRaises(ErrorKind::InvalidInput, 'rent.R1', fn() => Rent::adjust($amount, self::months('0')));
        }
    }

    /** @return list<string> */
    private static function months(string $first): array
    {
        return [$first, ...\array_fill(0, 11, '0.00')];
    }

    private function assertRaises(ErrorKind $kind, string $rule, \Closure $call): void
    {
        try {
            $call();
        } catch (BrasilInterfaceException $e) {
            self::assertSame($kind, $e->kind);
            self::assertSame($rule, $e->rule);

            return;
        }
        self::fail("no error, expected {$rule}");
    }
}
