<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\Internal\DocumentNumbers;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

final class DocumentNumbersTest extends TestCase
{
    /** @return list<array{\Closure(string): ?string, string, string}> */
    public static function numbers(): array
    {
        return [
            [DocumentNumbers::cnpjOf(...), '12ABC34501DE35', '12.abc.345/01de-35'],
            [DocumentNumbers::cnpjOf(...), '11222333000181', " 11.222.333/0001-81\u{a0}"],
            [DocumentNumbers::cpfOf(...), '11144477735', '111.444.777-35'],
            [DocumentNumbers::cpfOf(...), '52998224725', '529.982.247-25'],
            [DocumentNumbers::nfeKeyOf(...), '35261211222333000181550010000000011000000018', '3526 1211 2223 3300 0181 5500 1000 0000 0110 0000 0018'],
        ];
    }

    /**
     * The mask, spaces around and small letters go (C-NORM).
     *
     * @param \Closure(string): ?string $read
     */
    #[DataProvider('numbers')]
    public function testReadsANumber(\Closure $read, string $good, string $masked): void
    {
        self::assertSame([$good, $good], [$read($good), $read($masked)]);
        $bad = ['', substr($good, 1), "{$good}0", "{$good}\n0", $good . str_repeat(' ', 257), substr_replace($good, '_', 3, 0)];
        for ($i = 0; $i < strlen($good); $i++) {
            $bad[] = substr_replace($good, $good[$i] === '1' ? '2' : '1', $i, 1);
        }
        self::assertSame([], array_filter($bad, static fn(string $value): bool => $read($value) !== null));
    }

    /** Eleven equal digits are no CPF, though the check digits are right. */
    public function testRefusesACpfOfOneDigit(): void
    {
        self::assertSame([], array_filter(range(0, 9), static fn(int $digit): bool => DocumentNumbers::cpfOf(str_repeat((string) $digit, 11)) !== null));
    }

    /** U+017F in capital is S, and would make another text a number (C-NORM). */
    public function testFoldsOnlyAsciiLetters(): void
    {
        self::assertNull(DocumentNumbers::cnpjOf("12.\u{17f}bc.345/01de-35"));
        self::assertNull(DocumentNumbers::cpfOf("1234567890\u{669}"));
    }
}
