<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Generated\TestPersonData;
use BrasilInterface\Internal\Digits;

/**
 * Invented people for tests (testPerson.R1 to R11). **Test data only**: the CPF, the phone and the name can match those of a real person.
 *
 * Seeds are `mixed`, so a value that is not an int is checked here (R1).
 */
final class TestPerson
{
    private const MODULUS = 2147483647;
    private const MULTIPLIER = 48271;

    /**
     * An invented person for tests, whose fields fit each other. The same `$seed`, a whole number from 1 to 2147483646, gives the same
     * person in every language of the library.
     *
     * @param mixed $seed a whole number from 1 to 2147483646
     * @throws BrasilInterfaceException invalid_input when `$seed` is not a whole number from 1 to 2147483646
     */
    public static function fromSeed(mixed $seed): FakePerson
    {
        if (!\is_int($seed) || $seed < 1 || $seed >= self::MODULUS) {
            throw new BrasilInterfaceException(
                ErrorKind::InvalidInput,
                'testPerson.fromSeed',
                'testPerson.fromSeed: seed must be a whole number from 1 to 2147483646',
                rule: 'testPerson.R1',
            );
        }
        $draw = self::drawer($seed);
        $names = TestPersonData::NAMES;
        $family = $names['family'];

        // The order of the draws is part of the contract (R2): each draw is a statement of its own, in this order.
        $sex = $draw(2) === 0 ? 'F' : 'M';
        $first = self::pick($draw, $sex === 'F' ? $names['female'] : $names['male']);
        $i = $draw(\count($family));
        $last = $family[($i + 1 + $draw(\count($family) - 1)) % \count($family)];
        $motherName = self::pick($draw, $names['female']) . ' ' . $family[$i];
        $year = 1950 + $draw(55);
        $month = 1 + $draw(12);
        $day = 1 + $draw(28);
        $birthDate = \sprintf('%04d-%02d-%02d', $year, $month, $day);

        [$uf, $city, $code, $ddd, $cepStart, $cepEnd, $region] = TestPersonData::PLACES[$draw(\count(TestPersonData::PLACES))];
        $k = $draw(9);
        $start = $k + ($k >= (int) $region ? 1 : 0);
        $cpf = self::withCheckDigit(self::withCheckDigit($start . \sprintf('%07d', $draw(10000000)) . $region));
        $phone = $ddd . '9' . \sprintf('%08d', $draw(100000000));
        $from = (int) $cepStart;
        $cep = \sprintf('%08d', $from + $draw((int) $cepEnd - $from + 1));
        $number = (string) (1 + $draw(9999));

        return new FakePerson(
            name: "{$first} {$family[$i]} {$last}",
            sex: $sex,
            birthDate: $birthDate,
            motherName: $motherName,
            cpf: $cpf,
            email: \strtolower("{$first}.{$last}.{$seed}@example.com"),
            phone: $phone,
            street: 'Rua de Teste',
            number: $number,
            neighborhood: 'Bairro de Teste',
            city: $city,
            municipalityCode: $code,
            uf: $uf,
            cep: $cep,
        );
    }

    /**
     * The draws of a seed (R2): the generator starts at `$seed` and two steps go before the first draw. Each call takes one step
     * and returns the state mod `$n`.
     *
     * @return \Closure(int): int
     */
    private static function drawer(int $seed): \Closure
    {
        $state = $seed;
        $draw = static function (int $n) use (&$state): int {
            $state = ($state * self::MULTIPLIER) % self::MODULUS;

            return $state % $n;
        };
        $draw(1);
        $draw(1);

        return $draw;
    }

    /**
     * One draw picks an item of the list (R4, R6).
     *
     * @param \Closure(int): int $draw
     * @param list<string> $list
     */
    private static function pick(\Closure $draw, array $list): string
    {
        return $list[$draw(\count($list))];
    }

    /** The digits with their next check digit added (cpf.R3, cpf.R4): the weights run from the length + 1 down to 2. */
    private static function withCheckDigit(string $digits): string
    {
        return $digits . Digits::mod11(Digits::weightedSum($digits, \range(\strlen($digits) + 1, 2)));
    }
}
